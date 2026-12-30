import Foundation
import IOKit

/// Wraps `pmset disablesleep`. Ordinary power assertions don't cover closing the lid, and
/// this does. It needs root, so a one-time admin prompt installs a sudoers
/// rule permitting exactly two commands: turning it on and turning it off.
final class SleepLock {
    enum Failure: LocalizedError {
        case needsSetup, cancelled, setup(String), stuck
        var errorDescription: String? {
            switch self {
            case .needsSetup: "Awake needs a one-time admin approval. Turn it on to continue."
            case .cancelled: "Admin approval is needed to keep the Mac awake with the lid closed."
            case .setup(let message): "Setup failed: \(message)"
            case .stuck: "Sleep is still disabled. Run: sudo pmset -a disablesleep 0"
            }
        }
    }

    /// How to reach the system. Tests swap in a fake so they never touch real sleep settings.
    struct System {
        /// Shell command that sets the flag, given 1 or 0 as its last argument.
        var command = "/usr/bin/sudo -n \(SleepLock.pmset)"
        var isSleepDisabled: () -> Bool = { SleepLock.isSleepDisabled }
        var installRule: () throws -> Void = SleepLock.installRule
    }

    private static let pmset = "/usr/bin/pmset -a disablesleep"
    private let system: System

    init(system: System = System()) { self.system = system }
    deinit { try? release() }

    /// Holds the write end of a pipe to a shell that re-enables sleep on EOF. The pipe
    /// closes even if Awake crashes or is force-quit, so the setting never outlives us.
    private var guardian: (process: Process, pipe: Pipe)?

    static var isSleepDisabled: Bool { rootDomainFlag("SleepDisabled") }
    static var isLidClosed: Bool { rootDomainFlag("AppleClamshellState") }

    func engage(allowPrompt: Bool) throws {
        guard guardian == nil else { return }
        // Start the guardian first so there is no window without cleanup.
        try startGuardian()
        if disableSleep() { return }
        do {
            guard allowPrompt else { throw Failure.needsSetup }
            try system.installRule()
            guard disableSleep() else { throw Failure.setup("macOS did not accept the setting.") }
        } catch {
            try? release()
            throw error
        }
    }

    func release() throws {
        guard let (process, pipe) = guardian else { return }
        guardian = nil
        try? pipe.fileHandleForWriting.close()
        process.waitUntilExit()
        guard waitUntilSleepIs(disabled: false) else { throw Failure.stuck }
    }

    private func disableSleep() -> Bool {
        Shell.run("/bin/sh", ["-c", "\(system.command) 1"]).status == 0 && waitUntilSleepIs(disabled: true)
    }

    /// pmset returns a few milliseconds before macOS applies the setting.
    private func waitUntilSleepIs(disabled: Bool) -> Bool {
        let deadline = Date().addingTimeInterval(1)
        while system.isSleepDisabled() != disabled {
            if Date() >= deadline { return false }
            usleep(5_000)
        }
        return true
    }

    private func startGuardian() throws {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "trap '' HUP INT TERM; /bin/cat >/dev/null; \(system.command) 0"]
        process.standardInput = pipe
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        guardian = (process, pipe)
    }

    static var sudoRule: String { "#\(getuid()) ALL=(root) NOPASSWD: \(pmset) 0, \(pmset) 1" }

    /// AppleScript that asks for an admin password and installs the rule.
    static var installScript: String {
        // Validate before installing: a malformed sudoers file would break sudo.
        let script = """
        set -e; t=$(/usr/bin/mktemp); echo '\(sudoRule)' > $t; /usr/sbin/visudo -cf $t >/dev/null; \
        /bin/mkdir -p /etc/sudoers.d; /usr/bin/install -m 440 -o root -g wheel $t /etc/sudoers.d/awake; /bin/rm -f $t
        """
        return """
        do shell script "\(script)" with prompt "Awake needs permission to turn system sleep on and off. You'll only be asked once." with administrator privileges
        """
    }

    private static func installRule() throws {
        var error: NSDictionary?
        NSAppleScript(source: installScript)?.executeAndReturnError(&error)
        if let error {
            if error[NSAppleScript.errorNumber] as? Int == -128 { throw Failure.cancelled }
            throw Failure.setup(error[NSAppleScript.errorMessage] as? String ?? "unknown error")
        }
    }

    private static func rootDomainFlag(_ key: String) -> Bool {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        return IORegistryEntryCreateCFProperty(service, key as CFString, nil, 0)?
            .takeRetainedValue() as? Bool ?? false
    }
}

enum Shell {
    static func run(_ path: String, _ arguments: [String]) -> (status: Int32, output: String) {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = pipe
        do { try process.run() } catch { return (-1, "\(error)") }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: data, as: UTF8.self))
    }
}
