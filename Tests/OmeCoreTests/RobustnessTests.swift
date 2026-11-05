import Foundation
import Testing
@testable import OmeCore

@Suite struct ClipboardSafetyTests {
    @Test func ignoresPhoneTextWeJustPasted() {
        var sync = ClipboardSync()
        sync.expectPhoneEcho("é")
        #expect(sync.phoneChanged("é").isEmpty)
        #expect(sync.phoneChanged("otra cosa") == [.setMac("otra cosa")])
    }

    @Test func catchesUpAfterReconnect() {
        var sync = ClipboardSync()
        sync.connected = false
        #expect(sync.macChanged("copiado sin teléfono").isEmpty)
        sync.connected = true
        #expect(sync.reconnected(macText: "copiado sin teléfono") == [.setPhone("copiado sin teléfono", sequence: 1)])
        #expect(sync.reconnected(macText: "copiado sin teléfono").isEmpty)
    }

    @Test func skipsPasswordManagerCopies() {
        #expect(!ClipboardSync.shouldSync(types: ["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        #expect(!ClipboardSync.shouldSync(types: ["org.nspasteboard.TransientType"]))
        #expect(ClipboardSync.shouldSync(types: ["public.utf8-plain-text"]))
    }

    @Test func capsHugeTexts() {
        var sync = ClipboardSync()
        let huge = String(repeating: "a", count: 400_000)
        guard case let .setPhone(text, _)? = sync.macChanged(huge).first else {
            Issue.record("nothing sent")
            return
        }
        #expect(text.utf8.count <= ClipboardSync.maxBytes)
    }
}

@Suite struct PasteRestoreTests {
    @Test func keepsTheFirstPreviousWhileARestoreIsPending() {
        var restore = PasteRestore()
        #expect(restore.begin(current: "original") == "original")
        #expect(restore.begin(current: "ñ") == "original")
        restore.finish()
        #expect(restore.begin(current: "nuevo") == "nuevo")
    }
}

@Suite struct UnlockPolicyTests {
    @Test func failedStoredPinIsForgotten() {
        #expect(UnlockPolicy.next(after: .stillLocked, hadStoredPin: true) == .init(forgetStoredPin: true, askUser: true))
        #expect(UnlockPolicy.next(after: .needsPin, hadStoredPin: false) == .init(forgetStoredPin: false, askUser: true))
        #expect(UnlockPolicy.next(after: .unlocked, hadStoredPin: true) == .init(forgetStoredPin: false, askUser: false))
        #expect(UnlockPolicy.next(after: .dismissedSwipe, hadStoredPin: false) == .init(forgetStoredPin: false, askUser: false))
    }
}

@Suite struct UploadSafetyTests {
    @Test func collisionIsCaseInsensitive() {
        #expect(UploadPlanner.destinationName(for: "foto.jpg", existing: ["Foto.JPG"]) == "foto (2).jpg")
    }

    @Test func renameNeverOverwrites() {
        #expect(ShellPath.renameCommand(from: "/sdcard/Download/.t", to: "/sdcard/Download/a.txt").hasPrefix("mv -n "))
    }
}

@Suite struct AudioRobustnessTests {
    /// scrcpy sends codec id 0 (disabled) or 1 (error) when audio cannot be captured; that is not fatal.
    @Test func disabledAudioIsAnEventNotAnError() throws {
        var d = StreamDemuxer(kind: .audio, expectDummyByte: false, expectDeviceMeta: false)
        #expect(try d.feed(Data([0, 0, 0, 0])) == [.audioUnavailable])
        var e = StreamDemuxer(kind: .audio, expectDummyByte: false, expectDeviceMeta: false)
        #expect(try e.feed(Data([0, 0, 0, 1])) == [.audioUnavailable])
    }

    @Test func serviceDoesNotWakeTheScreen() {
        let cmd = ServerOptions(scid: 1, displaySize: (0, 0), target: .service).appProcessCommand()
        #expect(cmd.contains("power_on=false"))
    }

    @Test func unknownDeviceMessageIsReported() {
        var data = Data([0x7f, 1, 2, 3])
        #expect(throws: (any Error).self) { try DeviceMessage.parse(&data) }
    }
}

@Suite struct PCMRingTests {
    func stereo(_ frames: Int, _ value: Int16) -> Data {
        var d = Data()
        for _ in 0..<(frames * 2) { withUnsafeBytes(of: value.littleEndian) { d.append(contentsOf: $0) } }
        return d
    }

    func render(_ ring: PCMRing, frames: Int) -> [Float] {
        var left = [Float](repeating: 9, count: frames)
        var right = [Float](repeating: 9, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in ring.render(left: l.baseAddress!, right: r.baseAddress!, frames: frames) }
        }
        return left
    }

    @Test func holdsSilenceUntilPrebuffered() {
        let ring = PCMRing()
        ring.append(stereo(1_000, 16_384))
        #expect(render(ring, frames: 256).allSatisfy { $0 == 0 })
        ring.append(stereo(2_000, 16_384))
        let out = render(ring, frames: 512)
        #expect(out.last! > 0.49 && out.last! < 0.51)
    }

    @Test func fadesIn() {
        let ring = PCMRing()
        ring.append(stereo(4_800, 16_384))
        let out = render(ring, frames: 512)
        #expect(out[0] < 0.05)
        #expect(out[511] > 0.49)
    }

    @Test func capsLatency() {
        let ring = PCMRing()
        ring.append(stereo(48_000, 1))
        #expect(ring.bufferedFrames <= 7_200)
    }

    @Test func trimStaysFrameAligned() {
        let ring = PCMRing()
        ring.append(stereo(7_200, 100) + Data([1, 2]))
        ring.append(stereo(10, 200))
        #expect(ring.bufferedFrames <= 7_200)
        #expect(ring.bufferedFrames > 0)
    }
}
