import Foundation

public struct NightModeSync: Sendable {
    private var applied: (serial: String, dark: Bool)?

    public init() {}

    public static func command(dark: Bool) -> [String] {
        ["cmd", "uimode", "night", dark ? "yes" : "no"]
    }

    public mutating func needsApply(serial: String, dark: Bool) -> Bool {
        if let applied, applied.serial == serial, applied.dark == dark { return false }
        applied = (serial, dark)
        return true
    }

    public mutating func failed() {
        applied = nil
    }
}
