import AppKit
import Foundation
import Testing
@testable import OmeCore

@Suite struct InputTests {
    @Test func mapsCenterWithLetterbox() {
        let m = CoordinateMapper(viewSize: CGSize(width: 1000, height: 1000), videoSize: CGSize(width: 1920, height: 1080))
        #expect(m.position(forViewPoint: CGPoint(x: 500, y: 500)) == Position(x: 960, y: 540, width: 1920, height: 1080))
    }

    @Test func pointInBlackBarIsNil() {
        let m = CoordinateMapper(viewSize: CGSize(width: 1000, height: 1000), videoSize: CGSize(width: 1920, height: 1080))
        #expect(m.position(forViewPoint: CGPoint(x: 500, y: 10)) == nil)
    }

    @Test func flipsY() {
        let m = CoordinateMapper(viewSize: CGSize(width: 1920, height: 1080), videoSize: CGSize(width: 1920, height: 1080))
        #expect(m.position(forViewPoint: CGPoint(x: 0, y: 1080)) == Position(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test func clampedPositionKeepsDragInsideVideo() {
        let m = CoordinateMapper(viewSize: CGSize(width: 1000, height: 1000), videoSize: CGSize(width: 1920, height: 1080))
        #expect(m.clampedPosition(forViewPoint: CGPoint(x: 500, y: 10)) == Position(x: 960, y: 1079, width: 1920, height: 1080))
        #expect(m.clampedPosition(forViewPoint: CGPoint(x: -50, y: 2000)) == Position(x: 0, y: 0, width: 1920, height: 1080))
    }

    @Test func zeroVideoSizeIsNil() {
        let m = CoordinateMapper(viewSize: CGSize(width: 100, height: 100), videoSize: .zero)
        #expect(m.position(forViewPoint: CGPoint(x: 50, y: 50)) == nil)
    }

    @Test func returnMapsToEnter() {
        #expect(KeyMapper.androidKey(macKeyCode: 36) == 66)
        #expect(KeyMapper.androidKey(macKeyCode: 0) == nil)
        #expect(KeyMapper.metaState([.shift]) == 0x41)
        #expect(KeyMapper.metaState([.command]) == 0)
    }

    @Test func asciiUsesInjectText() {
        #expect(TextInputRouter.steps(for: "hola", clipboardSequence: 7, restoring: nil).map(\.message) == [.injectText("hola")])
    }

    @Test func nonAsciiUsesClipboardPaste() {
        #expect(TextInputRouter.steps(for: "mañana 👍", clipboardSequence: 7, restoring: nil)
            == [.init(message: .setClipboard(sequence: 7, paste: true, text: "mañana 👍"), delay: .zero)])
    }

    @Test func restoresPhoneClipboardAfterPaste() {
        #expect(TextInputRouter.steps(for: "mañana", clipboardSequence: 7, restoring: "previo") == [
            .init(message: .setClipboard(sequence: 7, paste: true, text: "mañana"), delay: .zero),
            .init(message: .setClipboard(sequence: 0, paste: false, text: "previo"), delay: .milliseconds(300)),
        ])
    }

    @Test func asciiNeedsNoRestore() {
        #expect(TextInputRouter.steps(for: "hola", clipboardSequence: 7, restoring: "previo")
            == [.init(message: .injectText("hola"), delay: .zero)])
    }

    @Test func debounceCoalesces() async throws {
        let sent = SentSizes()
        let d = ResizeDebouncer(delay: .milliseconds(150)) { w, h in sent.append(w, h) }
        for i in 0..<20 {
            d.windowDidResize(to: CGSize(width: 982 + i, height: 582 + i), backingScale: 2)
            try await Task.sleep(for: .milliseconds(5))
        }
        try await Task.sleep(for: .milliseconds(400))
        #expect(sent.values == [Size(w: 2000, h: 1200)])
    }

    @Test func debounceEnforcesMinimum() async throws {
        let sent = SentSizes()
        let d = ResizeDebouncer(delay: .milliseconds(50)) { w, h in sent.append(w, h) }
        d.windowDidResize(to: CGSize(width: 100, height: 100), backingScale: 1)
        for _ in 0..<250 where sent.values.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(sent.values == [Size(w: 320, h: 240)])
    }
}

struct Size: Equatable { let w: UInt16; let h: UInt16 }

final class SentSizes: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [Size] = []
    var values: [Size] { lock.withLock { _values } }
    func append(_ w: UInt16, _ h: UInt16) { lock.withLock { _values.append(Size(w: w, h: h)) } }

    @Test func commandShortcutsMapToPhoneEditing() {
        #expect(KeyMapper.commandShortcut("v", macClipboard: "hola") == [.setClipboard(sequence: 0, paste: true, text: "hola")])
        #expect(KeyMapper.commandShortcut("v", macClipboard: nil).isEmpty)
        #expect(KeyMapper.commandShortcut("c", macClipboard: nil)
            == [.injectKeycode(action: 0, keycode: 278, repeat: 0, metaState: 0), .injectKeycode(action: 1, keycode: 278, repeat: 0, metaState: 0)])
        #expect(KeyMapper.commandShortcut("x", macClipboard: nil).first == .injectKeycode(action: 0, keycode: 277, repeat: 0, metaState: 0))
        #expect(KeyMapper.commandShortcut("a", macClipboard: nil).first == .injectKeycode(action: 0, keycode: 29, repeat: 0, metaState: 0x3000))
        #expect(KeyMapper.commandShortcut("q", macClipboard: nil).isEmpty)
    }
}

@Suite struct TypedRunTests {
    @Test func pressAndHoldReplacesBaseLetter() {
        var run = TypedRun()
        #expect(run.insert("e", replacing: NSRange(location: NSNotFound, length: 0)) == 0)
        #expect(run.selectedRange == NSRange(location: 1, length: 0))
        #expect(run.insert("é", replacing: NSRange(location: 0, length: 1)) == 1)
        #expect(run.text == "é")
    }

    @Test func plainTypingAppends() {
        var run = TypedRun()
        _ = run.insert("ho", replacing: NSRange(location: NSNotFound, length: 0))
        #expect(run.insert("la", replacing: NSRange(location: NSNotFound, length: 0)) == 0)
        #expect(run.text == "hola")
    }

    @Test func replacementOutsideRunDeletesNothing() {
        var run = TypedRun()
        #expect(run.insert("ñ", replacing: NSRange(location: 3, length: 1)) == 0)
        #expect(run.text == "ñ")
    }

    @Test func backspaceAndResetTrackThePhoneField() {
        var run = TypedRun()
        _ = run.insert("ab", replacing: NSRange(location: NSNotFound, length: 0))
        run.deleteBackward()
        #expect(run.text == "a")
        run.reset()
        #expect(run.selectedRange == NSRange(location: 0, length: 0))
    }
}
