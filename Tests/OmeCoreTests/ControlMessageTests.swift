import Foundation
import Testing
@testable import OmeCore

@Suite struct ControlMessageTests {
    @Test func keycode() {
        let m = ControlMessage.injectKeycode(action: 1, keycode: 66, repeat: 5, metaState: 0x41)
        #expect(m.serialized() == Data([0, 0x01, 0, 0, 0, 0x42, 0, 0, 0, 0x05, 0, 0, 0, 0x41]))
    }

    @Test func text() {
        #expect(ControlMessage.injectText("hello, world!").serialized()
            == Data([1, 0, 0, 0, 0x0d]) + Data("hello, world!".utf8))
    }

    @Test func touch() {
        let p = Position(x: 100, y: 200, width: 1080, height: 1920)
        let m = ControlMessage.injectTouch(action: 0, pointerId: 0x1234567887654321, position: p,
                                           pressure: 1.0, actionButton: 1, buttons: 1)
        #expect(m.serialized() == Data([2, 0x00,
            0x12, 0x34, 0x56, 0x78, 0x87, 0x65, 0x43, 0x21,
            0, 0, 0, 0x64, 0, 0, 0, 0xc8, 0x04, 0x38, 0x07, 0x80,
            0xff, 0xff, 0, 0, 0, 1, 0, 0, 0, 1]))
    }

    @Test func scroll() {
        let p = Position(x: 260, y: 1026, width: 1080, height: 1920)
        let m = ControlMessage.injectScroll(position: p, hScroll: 16, vScroll: -16, buttons: 1)
        #expect(m.serialized() == Data([3, 0, 0, 0x01, 0x04, 0, 0, 0x04, 0x02, 0x04, 0x38, 0x07, 0x80,
                                        0x7f, 0xff, 0x80, 0x00, 0, 0, 0, 1]))
    }

    @Test func clipboard() {
        let m = ControlMessage.setClipboard(sequence: 0x0102030405060708, paste: true, text: "hello, world!")
        #expect(m.serialized() == Data([9, 1, 2, 3, 4, 5, 6, 7, 8, 1, 0, 0, 0, 0x0d]) + Data("hello, world!".utf8))
    }

    @Test func startApp() {
        #expect(ControlMessage.startApp("firefox").serialized() == Data([16, 7]) + Data("firefox".utf8))
    }

    @Test func resizeDisplay() {
        #expect(ControlMessage.resizeDisplay(width: 1920, height: 1080).serialized()
            == Data([21, 0x07, 0x80, 0x04, 0x38]))
    }

    @Test func startAppTruncatesOnCharacterBoundary() {
        let name = String(repeating: "é", count: 200)
        let out = ControlMessage.startApp(name).serialized()
        #expect(out[1] == 254)
        #expect(out.count == 256)
        #expect(String(data: out.dropFirst(2), encoding: .utf8) != nil)
    }

    @Test func simpleTypes() {
        #expect(ControlMessage.backOrScreenOn(action: 1).serialized() == Data([4, 1]))
        #expect(ControlMessage.setDisplayPower(on: true).serialized() == Data([10, 1]))
        #expect(ControlMessage.resetVideo.serialized() == Data([17]))
    }

    @Test func scanFile() {
        #expect(ControlMessage.scanFile("/sdcard/Download").serialized()
            == Data([22, 0, 0, 0, 0x10]) + Data("/sdcard/Download".utf8))
    }
}
