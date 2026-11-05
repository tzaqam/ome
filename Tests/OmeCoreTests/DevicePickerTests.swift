import Testing
@testable import OmeCore

@Suite struct DevicePickerTests {
    let phone = AdbDevice(serial: "R58", state: "device", model: "SM_G975F", isUSB: true)
    let emulator = AdbDevice(serial: "emulator-5554", state: "device", model: "sdk_gphone64_arm64", isUSB: false)
    let wifi = AdbDevice(serial: "192.0.2.5:5555", state: "device", model: "X", isUSB: false)

    @Test func realPhoneWinsOverEmulator() {
        #expect(DevicePicker.pick([emulator, phone], preferred: nil) == phone)
    }

    @Test func emulatorIsUsedWhenAlone() {
        #expect(DevicePicker.pick([wifi, emulator], preferred: nil) == emulator)
    }

    @Test func preferredSerialWins() {
        #expect(DevicePicker.pick([phone, emulator], preferred: "emulator-5554") == emulator)
        #expect(DevicePicker.pick([phone], preferred: "emulator-5554") == phone)
    }

    @Test func networkAndUnreadyDevicesAreIgnored() {
        let offline = AdbDevice(serial: "R58", state: "offline", model: nil, isUSB: true)
        #expect(DevicePicker.pick([wifi, offline], preferred: nil) == nil)
    }

    @Test func setupSeesEmulatorAsPhone() {
        #expect(PhoneState.from([emulator]) == .ready("sdk_gphone64_arm64"))
    }

    @Test func windowStaysOnItsPhone() {
        var binding = DeviceBinding()
        #expect(binding.ready(in: [phone, emulator], preferred: nil) == "R58")
        #expect(binding.ready(in: [emulator], preferred: nil) == nil)
        #expect(binding.ready(in: [emulator], preferred: "emulator-5554") == nil)
        #expect(binding.ready(in: [emulator, phone], preferred: "emulator-5554") == "R58")
    }

    @Test func bindingWaitsForAFirstDevice() {
        var binding = DeviceBinding()
        #expect(binding.ready(in: [], preferred: nil) == nil)
        #expect(binding.ready(in: [emulator], preferred: nil) == "emulator-5554")
    }

    @Test func otherLocalDevicesLoseTheLink() {
        #expect(DevicePicker.others([phone, emulator, wifi], active: "R58") == ["emulator-5554"])
        #expect(DevicePicker.others([phone], active: "R58").isEmpty)
    }

    @Test func choicesListOnlyUsableDevices() {
        let offline = AdbDevice(serial: "X1", state: "offline", model: nil, isUSB: true)
        #expect(DevicePicker.choices([wifi, phone, offline, emulator]) == [phone, emulator])
    }
}
