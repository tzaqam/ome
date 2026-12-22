import Foundation

extension AdbDevice {
    public var isLocal: Bool { isUSB || serial.hasPrefix("emulator-") }
}

public enum DevicePicker {
    /// `defaults write dev.ome.Ome preferredSerial <serial>` pins a device (e.g. an emulator while a phone is plugged in).
    public static var preferredSerial: String? {
        // UserDefaults refuses a suite named after the running app's own bundle id, so the agent reads its standard domain.
        let shared = Bundle.main.bundleIdentifier == agentDomain ? .standard : UserDefaults(suiteName: agentDomain)
        return shared?.string(forKey: "preferredSerial")
    }

    private static let agentDomain = "dev.ome.Ome"

    public static func setPreferredSerial(_ serial: String?) {
        UserDefaults.standard.set(serial, forKey: "preferredSerial")
    }

    public static func choices(_ devices: [AdbDevice]) -> [AdbDevice] {
        devices.filter { $0.isLocal && $0.state == "device" }
    }

    public static func pick(_ devices: [AdbDevice], preferred: String? = DevicePicker.preferredSerial) -> AdbDevice? {
        let ready = choices(devices)
        if let preferred, let match = ready.first(where: { $0.serial == preferred }) { return match }
        return ready.first(where: \.isUSB) ?? ready.first
    }

    public static func others(_ devices: [AdbDevice], active: String) -> [String] {
        choices(devices).map(\.serial).filter { $0 != active }
    }
}

public struct DeviceBinding: Sendable {
    private var serial: String?

    public init() {}

    public mutating func ready(in devices: [AdbDevice], preferred: String?) -> String? {
        guard let serial else {
            serial = DevicePicker.pick(devices, preferred: preferred)?.serial
            return serial
        }
        return DevicePicker.choices(devices).contains { $0.serial == serial } ? serial : nil
    }
}

extension Adb {
    public func pickDevice() async -> AdbDevice? {
        DevicePicker.pick((try? await devices()) ?? [])
    }
}
