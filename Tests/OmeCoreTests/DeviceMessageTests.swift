import Foundation
import Testing
@testable import OmeCore

@Suite struct DeviceMessageTests {
    @Test func parsesScrcpyClipboardVector() throws {
        var data = Data([0x00, 0x00, 0x00, 0x00, 0x03, 0x41, 0x42, 0x43])
        #expect(try DeviceMessage.parse(&data) == .clipboard("ABC"))
        #expect(data.isEmpty)
    }

    @Test func parsesAck() throws {
        var data = Data([0x01, 1, 2, 3, 4, 5, 6, 7, 8])
        #expect(try DeviceMessage.parse(&data) == .ackClipboard(sequence: 0x0102030405060708))
    }

    @Test func waitsForMissingBytes() throws {
        var data = Data([0x00, 0x00, 0x00, 0x00, 0x03, 0x41])
        #expect(try DeviceMessage.parse(&data) == nil)
        #expect(data.count == 6)
        data.append(contentsOf: [0x42, 0x43, 0x01])
        #expect(try DeviceMessage.parse(&data) == .clipboard("ABC"))
        #expect(data == Data([0x01]))
    }
}

@Suite struct ClipboardSyncTests {
    @Test func noEchoFromPhone() {
        var sync = ClipboardSync()
        #expect(sync.macChanged("hola") == [.setPhone("hola", sequence: 1)])
        #expect(sync.phoneChanged("hola").isEmpty)
    }

    @Test func noEchoFromMac() {
        var sync = ClipboardSync()
        #expect(sync.phoneChanged("x") == [.setMac("x")])
        #expect(sync.macChanged("x").isEmpty)
    }

    @Test func distinctTextFlows() {
        var sync = ClipboardSync()
        _ = sync.macChanged("a")
        #expect(sync.phoneChanged("b") == [.setMac("b")])
        #expect(sync.macChanged("c") == [.setPhone("c", sequence: 2)])
    }

    @Test func remembersLastPhoneText() {
        var sync = ClipboardSync()
        _ = sync.phoneChanged("previo")
        #expect(sync.lastPhoneText == "previo")
        _ = sync.macChanged("nuevo")
        #expect(sync.lastPhoneText == "nuevo")
    }
}
