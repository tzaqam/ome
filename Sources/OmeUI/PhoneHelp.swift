import Foundation
import OmeCore

public struct PhoneHelp: Sendable {
    private let adb: Adb
    private let bound: @Sendable () -> String?

    public init(adb: Adb, bound: @escaping @Sendable () -> String? = { nil }) {
        self.adb = adb
        self.bound = bound
    }

    public func state() async -> PhoneState {
        PhoneState.from((try? await adb.devices()) ?? [], bound: bound(), preferred: DevicePicker.preferredSerial)
    }

    public func inputBlockedHint() async -> String {
        guard let serial = await serial() else { return ManufacturerHints.inputBlocked(manufacturer: "") }
        return ManufacturerHints.inputBlocked(manufacturer: await ManufacturerHints.manufacturer(adb: adb, serial: serial))
    }

    func load() async -> PhoneLoad.Sample? {
        guard let serial = await serial() else { return nil }
        return await PhoneLoad.sample(adb: adb, serial: serial)
    }

    public func openDeveloperSettings() async {
        guard let serial = await serial() else { return }
        await ManufacturerHints.openDeveloperSettings(adb: adb, serial: serial)
    }

    private func serial() async -> String? {
        if let bound = bound() { return bound }
        return await adb.pickDevice()?.serial
    }
}
