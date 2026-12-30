/// Decisions kept free of system calls, so they can be tested.
enum Policy {
    static let batteryFloor = 10

    static func isBatteryLow(_ level: Int) -> Bool { level <= batteryFloor }

    /// Only a shut lid with no monitor leaves the desktop without a screen.
    static func needsVirtualDisplay(isOn: Bool, lidClosed: Bool, hasExternalDisplay: Bool) -> Bool {
        isOn && lidClosed && !hasExternalDisplay
    }
}
