import AppKit
import IOKit.ps
import IOKit.pwr_mgt
import ServiceManagement

@MainActor
final class AwakeModel: ObservableObject {
    @Published private(set) var isOn = false
    @Published private(set) var message: String?
    @Published private(set) var screenLocks = false
    @Published private(set) var opensAtLogin = false
    @Published var stopsOnLowBattery: Bool {
        didSet {
            defaults.set(stopsOnLowBattery, forKey: "stopsOnLowBattery")
            checkBattery()
        }
    }

    private let defaults = UserDefaults.standard
    private let sleepLock = SleepLock()
    private var systemAssertion: IOPMAssertionID = 0
    private var displayAssertion: IOPMAssertionID = 0
    private var virtualDisplay: VirtualDisplay?
    private var panelSize = CGSize(width: 1512, height: 982)
    private var notifyPort: IONotificationPortRef?
    private var lidNotification: io_object_t = 0

    init() {
        defaults.register(defaults: ["stopsOnLowBattery": true])
        stopsOnLowBattery = defaults.bool(forKey: "stopsOnLowBattery")
        observeSystem()
        refresh()
        if defaults.bool(forKey: "isOn") { turnOn(allowPrompt: false) }
    }

    // MARK: On / off

    func toggle() { isOn ? turnOff() : turnOn(allowPrompt: true) }

    private func turnOn(allowPrompt: Bool) {
        if stopsOnLowBattery, let level = Self.batteryLevelIfUnplugged, Policy.isBatteryLow(level) {
            message = "Battery is at \(level)%. Plug in to turn Awake on."
            return
        }
        do {
            try sleepLock.engage(allowPrompt: allowPrompt)
        } catch {
            message = error.localizedDescription
            return
        }
        message = nil
        isOn = true
        defaults.set(true, forKey: "isOn")
        systemAssertion = Self.assert(kIOPMAssertPreventUserIdleSystemSleep)
        updateDisplay()
    }

    func turnOff(reason: String? = nil) {
        guard isOn else { return }
        defaults.set(false, forKey: "isOn")
        stop(reason: reason)
        // The lid was shut while we held sleep off, so macOS won't re-check it by itself.
        if SleepLock.isLidClosed, !VirtualDisplay.hasExternalDisplay {
            let port = IOPMFindPowerManagement(mach_port_t(MACH_PORT_NULL))
            IOPMSleepSystem(port)
            IOServiceClose(port)
        }
    }

    /// Quitting restores normal sleep but remembers the switch for the next launch.
    func prepareToQuit() {
        if isOn { stop(reason: nil) }
    }

    private func stop(reason: String?) {
        isOn = false
        message = reason
        do { try sleepLock.release() } catch { message = error.localizedDescription }
        Self.release(&systemAssertion)
        updateDisplay()
    }

    // MARK: Display

    /// Lid open: do nothing, and the panel sleeps on its usual timer.
    /// Lid shut with no monitor: swap in the virtual display and keep it from idling.
    private func updateDisplay() {
        let lidClosed = SleepLock.isLidClosed
        if !lidClosed, let size = VirtualDisplay.builtInSize { panelSize = size }

        let wanted = Policy.needsVirtualDisplay(isOn: isOn, lidClosed: lidClosed,
                                               hasExternalDisplay: VirtualDisplay.hasExternalDisplay)
        if wanted, virtualDisplay == nil {
            virtualDisplay = VirtualDisplay(size: panelSize)
            displayAssertion = Self.assert(kIOPMAssertPreventUserIdleDisplaySleep)
            // Wake the session in case the display had already gone to sleep.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Awake: lid closed" as CFString, kIOPMUserActiveLocal, &activity)
            if virtualDisplay == nil { message = "Couldn't create a virtual display. Computer use may not work with the lid closed." }
        } else if !wanted {
            virtualDisplay = nil
            Self.release(&displayAssertion)
        }
    }

    private static func assert(_ type: String) -> IOPMAssertionID {
        var id: IOPMAssertionID = 0
        IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                    "Awake is on" as CFString, &id)
        return id
    }

    private static func release(_ id: inout IOPMAssertionID) {
        if id != 0 { IOPMAssertionRelease(id) }
        id = 0
    }

    // MARK: System events

    private func observeSystem() {
        let context = Unmanaged.passUnretained(self).toOpaque()

        // Lid open/close.
        let port = IONotificationPortCreate(kIOMainPortDefault)
        IONotificationPortSetDispatchQueue(port, .main)
        notifyPort = port
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        IOServiceAddInterestNotification(port, service, kIOGeneralInterest, { context, _, _, _ in
            let model = Unmanaged<AwakeModel>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { model.updateDisplay() }
        }, context, &lidNotification)
        IOObjectRelease(service)

        // Monitors plugged in or out.
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateDisplay() }
        }

        // Battery level and charger.
        let source = IOPSNotificationCreateRunLoopSource({ context in
            let model = Unmanaged<AwakeModel>.fromOpaque(context!).takeUnretainedValue()
            MainActor.assumeIsolated { model.checkBattery() }
        }, context).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
    }

    private func checkBattery() {
        guard isOn, stopsOnLowBattery, let level = Self.batteryLevelIfUnplugged, Policy.isBatteryLow(level) else { return }
        turnOff(reason: "Turned off because the battery reached \(level)%.")
    }

    private static var batteryLevelIfUnplugged: Int? {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        guard IOPSGetProvidingPowerSourceType(info).takeUnretainedValue() as String == kIOPSBatteryPowerValue else { return nil }
        let sources = IOPSCopyPowerSourcesList(info).takeRetainedValue() as [CFTypeRef]
        for source in sources {
            if let details = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
               details[kIOPSTypeKey] as? String == kIOPSInternalBatteryType {
                return details[kIOPSCurrentCapacityKey] as? Int
            }
        }
        return nil
    }

    // MARK: Settings

    /// Re-reads what can change outside the app; called whenever the panel opens.
    func refresh() {
        opensAtLogin = SMAppService.mainApp.status == .enabled
        let lock = Shell.run("/usr/sbin/sysadminctl", ["-screenLock", "status"]).output
        screenLocks = !lock.isEmpty && !lock.contains("screenLock is off")
    }

    func setOpensAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            message = "Couldn't change the login item: \(error.localizedDescription)"
        }
        if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    func openLockSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")!)
    }
}
