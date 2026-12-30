// Run with: make test
// Everything here uses a fake pmset, so the Mac's real sleep setting is never touched.
import Foundation

/// Stands in for `sudo pmset -a disablesleep`: a script that keeps the flag in a file.
struct FakeMac {
    let folder: URL

    init(folder: URL) { self.folder = folder }

    init() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("awake-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let script = """
        #!/bin/sh
        cd "$(/usr/bin/dirname "$0")" || exit 1
        echo "$1" >> calls
        [ -e denied ] && exit 1
        [ -e ignored ] && exit 0
        [ "$1" = 0 ] && [ -e stuck ] && exit 1
        [ -e slow ] && { (/bin/sleep 0.2; echo "$1" > flag) >/dev/null 2>&1 & exit 0; }
        echo "$1" > flag
        """
        try script.write(to: folder.appendingPathComponent("pmset"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.appendingPathComponent("pmset").path)
    }

    private func read(_ name: String) -> String {
        (try? String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)) ?? ""
    }

    var isSleepDisabled: Bool { read("flag") == "1\n" }
    var calls: [String] { read("calls").split(separator: "\n").map(String.init) }

    /// Faults: "denied" (no sudo rule), "ignored" (accepted, no effect), "stuck" (can't restore),
    /// "slow" (takes effect a moment after the command returns, as the real one does).
    func set(_ fault: String, _ on: Bool = true) {
        let url = folder.appendingPathComponent(fault)
        if on { try! Data().write(to: url) } else { try? FileManager.default.removeItem(at: url) }
    }

    func lock(installRule: @escaping () throws -> Void = { fatalError("unexpected admin prompt") }) -> SleepLock {
        SleepLock(system: .init(command: "'\(folder.path)/pmset'", isSleepDisabled: { isSleepDisabled }, installRule: installRule))
    }

    func remove() { try? FileManager.default.removeItem(at: folder) }
}

// The crash tests run this program again as a stand-in for the app, then end it.
if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--hold" {
    let lock = FakeMac(folder: URL(fileURLWithPath: CommandLine.arguments[2])).lock()
    try lock.engage(allowPrompt: false)
    print("ready")
    fflush(stdout)
    withExtendedLifetime(lock) { while true { sleep(60) } }
}

var failures = 0
func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok    \(name)" : "FAIL  \(name)")
    if !condition { failures += 1 }
}

func eventually(_ condition: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
        if condition() { return true }
        usleep(20_000)
    }
    return condition()
}

func error(_ body: () throws -> Void) -> SleepLock.Failure? {
    do { try body(); return nil } catch { return error as? SleepLock.Failure }
}

func withMac(_ body: (FakeMac) throws -> Void) throws {
    let mac = try FakeMac()
    defer { mac.remove() }
    try body(mac)
}

// MARK: On and off

try withMac { mac in
    let lock = mac.lock()
    try lock.engage(allowPrompt: false)
    check(mac.isSleepDisabled, "on: sleep is disabled")
    try lock.engage(allowPrompt: false)
    check(mac.calls == ["1"], "on: turning on twice does nothing extra")
    try lock.release()
    check(!mac.isSleepDisabled, "off: sleep is restored before release returns")
    try lock.release()
    check(mac.calls == ["1", "0"], "off: turning off twice does nothing extra")
    try lock.engage(allowPrompt: false)
    check(mac.isSleepDisabled, "on: works again after turning off")
    try lock.release()
}

try withMac { mac in
    mac.set("slow")
    let lock = mac.lock()
    check(error { try lock.engage(allowPrompt: false) } == nil && mac.isSleepDisabled, "on: waits for the setting to take effect")
    check(error { try lock.release() } == nil && !mac.isSleepDisabled, "off: waits for the setting to take effect")
}

// MARK: Setup

try withMac { mac in
    mac.set("denied")
    if case .needsSetup? = error({ try mac.lock().engage(allowPrompt: false) }) {
        check(true, "setup: launching without the rule never prompts")
    } else { check(false, "setup: launching without the rule never prompts") }

    var prompts = 0
    let lock = mac.lock { prompts += 1; mac.set("denied", false) }
    try lock.engage(allowPrompt: true)
    check(prompts == 1 && mac.isSleepDisabled, "setup: one prompt, then sleep is disabled")
    try lock.release()
    try lock.engage(allowPrompt: true)
    check(prompts == 1, "setup: not asked again")
    try lock.release()
}

try withMac { mac in
    mac.set("denied")
    let lock = mac.lock { throw SleepLock.Failure.cancelled }
    if case .cancelled? = error({ try lock.engage(allowPrompt: true) }) {
        check(!mac.isSleepDisabled, "setup: cancelling leaves sleep alone")
    } else { check(false, "setup: cancelling leaves sleep alone") }
    mac.set("denied", false)
    try lock.engage(allowPrompt: false)
    check(mac.isSleepDisabled, "setup: can be retried after cancelling")
    try lock.release()
}

// MARK: pmset misbehaving

try withMac { mac in
    mac.set("ignored")
    if case .setup? = error({ try mac.lock {}.engage(allowPrompt: true) }) {
        check(mac.calls.last == "0", "failure: reports a setting that didn't take, and cleans up")
    } else { check(false, "failure: reports a setting that didn't take, and cleans up") }
}

try withMac { mac in
    let lock = mac.lock()
    try lock.engage(allowPrompt: false)
    mac.set("stuck")
    if case .stuck? = error({ try lock.release() }) {
        check(true, "failure: says so if sleep couldn't be restored")
    } else { check(false, "failure: says so if sleep couldn't be restored") }
}

// MARK: The app ending unexpectedly

for (signal, name) in [(SIGKILL, "force quit"), (SIGSEGV, "crash"), (SIGTERM, "terminate")] {
    try withMac { mac in
        let app = Process(), output = Pipe()
        app.executableURL = Bundle.main.executableURL
        app.arguments = ["--hold", mac.folder.path]
        app.standardOutput = output
        try app.run()
        _ = output.fileHandleForReading.availableData // "ready", or empty if it died
        let wasDisabled = mac.isSleepDisabled
        kill(app.processIdentifier, signal)
        app.waitUntilExit()
        check(wasDisabled && eventually { !mac.isSleepDisabled }, "\(name): sleep is restored")
    }
}

try withMac { mac in
    var lock: SleepLock? = mac.lock()
    try lock?.engage(allowPrompt: false)
    lock = nil
    check(eventually { !mac.isSleepDisabled }, "dropped without release: sleep is restored")
}

// MARK: The sudo rule

let ruleFile = FileManager.default.temporaryDirectory.appendingPathComponent("awake-rule-\(UUID().uuidString)")
try (SleepLock.sudoRule + "\n").write(to: ruleFile, atomically: true, encoding: .utf8)
check(Shell.run("/usr/sbin/visudo", ["-cf", ruleFile.path]).status == 0, "rule: valid sudoers syntax")
try? FileManager.default.removeItem(at: ruleFile)

let allowed = SleepLock.sudoRule.components(separatedBy: "NOPASSWD: ").last!.components(separatedBy: ", ")
let command = SleepLock.System().command
check(allowed.map { "/usr/bin/sudo -n " + $0 } == ["\(command) 0", "\(command) 1"], "rule: allows exactly the two commands Awake runs")

var compileError: NSDictionary?
check(NSAppleScript(source: SleepLock.installScript)?.compileAndReturnError(&compileError) == true, "rule: the admin prompt script compiles")

// MARK: Policy

check(Policy.isBatteryLow(10) && !Policy.isBatteryLow(11), "battery: low at 10% and below")
check(Policy.needsVirtualDisplay(isOn: true, lidClosed: true, hasExternalDisplay: false), "display: virtual one with the lid shut")
check(!Policy.needsVirtualDisplay(isOn: true, lidClosed: true, hasExternalDisplay: true), "display: none with a monitor attached")
check(!Policy.needsVirtualDisplay(isOn: true, lidClosed: false, hasExternalDisplay: false), "display: none with the lid open")
check(!Policy.needsVirtualDisplay(isOn: false, lidClosed: true, hasExternalDisplay: false), "display: none while Awake is off")

print(failures == 0 ? "All passed" : "\(failures) failed")
exit(failures == 0 ? 0 : 1)
