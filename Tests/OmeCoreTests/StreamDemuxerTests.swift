import Foundation
import Testing
@testable import OmeCore

@Suite struct StreamDemuxerTests {
    static func name(_ s: String) -> Data {
        var d = Data(s.utf8)
        d.append(Data(count: 64 - d.count))
        return d
    }

    static let session1080 = Data([0x80, 0, 0, 0, 0, 0, 0x07, 0x80, 0, 0, 0x04, 0x38])
    static let configPacket = Data([0x40, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0, 0, 1])
    static let handshake = Data([0x00]) + name("SM-G975F") + Data([0x68, 0x32, 0x36, 0x34]) + session1080 + configPacket

    static let expected: [StreamEvent] = [
        .deviceName("SM-G975F"),
        .codec(.h264),
        .session(width: 1920, height: 1080, clientResized: false),
        .packet(pts: 0, isConfig: true, isKeyFrame: false, payload: Data([0, 0, 0, 1])),
    ]

    @Test func parsesFullHandshakeAndOnePacket() throws {
        var d = StreamDemuxer(expectDummyByte: true, expectDeviceMeta: true)
        #expect(try d.feed(Self.handshake) == Self.expected)
    }

    @Test func handlesArbitraryChunking() throws {
        var d = StreamDemuxer(expectDummyByte: true, expectDeviceMeta: true)
        var events: [StreamEvent] = []
        for byte in Self.handshake {
            events += try d.feed(Data([byte]))
        }
        #expect(events == Self.expected)
    }

    @Test func clientResizedFlag() throws {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: false)
        let events = try d.feed(Data([0x68, 0x32, 0x36, 0x34, 0x80, 0, 0, 0x01, 0, 0, 0x04, 0x00, 0, 0, 0x02, 0x40]))
        #expect(events == [.codec(.h264), .session(width: 1024, height: 576, clientResized: true)])
    }

    @Test func keyFrameAndPts() throws {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: false)
        let packet = Data([0x20, 0, 0, 0, 0, 0, 0x30, 0x39, 0, 0, 0, 1, 0xAA])
        let events = try d.feed(Data([0x68, 0x32, 0x36, 0x34]) + Self.session1080 + packet)
        #expect(events.last == .packet(pts: 12345, isConfig: false, isKeyFrame: true, payload: Data([0xAA])))
    }

    @Test func mediaBeforeSessionThrows() {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: false)
        #expect(throws: StreamDemuxerError.unexpectedMediaBeforeSession) {
            try d.feed(Data([0x68, 0x32, 0x36, 0x34]) + Self.configPacket)
        }
    }

    @Test func zeroSizedSessionThrows() {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: false)
        #expect(throws: StreamDemuxerError.invalidSessionSize) {
            try d.feed(Data([0x68, 0x32, 0x36, 0x34, 0x80, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0x04, 0x38]))
        }
    }

    @Test func unknownCodecThrows() {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: false)
        #expect(throws: StreamDemuxerError.unknownCodec(0xdeadbeef)) {
            try d.feed(Data([0xde, 0xad, 0xbe, 0xef]))
        }
    }

    @Test func noDummyByteWhenNotExpected() throws {
        var d = StreamDemuxer(expectDummyByte: false, expectDeviceMeta: true)
        let events = try d.feed(Self.name("Pixel") + Data([0x68, 0x32, 0x36, 0x35]))
        #expect(events == [.deviceName("Pixel"), .codec(.h265)])
    }
}
