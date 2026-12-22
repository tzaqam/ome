import Foundation
import Testing
@testable import OmeCore

@Suite struct AudioDemuxTests {
    @Test func rawAudioWithoutSessions() throws {
        var d = StreamDemuxer(kind: .audio, expectDummyByte: true, expectDeviceMeta: true)
        let packet = Data([0, 0, 0, 0, 0, 0, 0, 7, 0, 0, 0, 4, 1, 2, 3, 4])
        let events = try d.feed(Data([0]) + StreamDemuxerTests.name("SM-G975F") + Data([0x00, 0x72, 0x61, 0x77]) + packet)
        #expect(events == [
            .deviceName("SM-G975F"),
            .audioCodec(.raw),
            .packet(pts: 7, isConfig: false, isKeyFrame: false, payload: Data([1, 2, 3, 4])),
        ])
    }

    @Test func videoStillRequiresSession() {
        var d = StreamDemuxer(kind: .video, expectDummyByte: false, expectDeviceMeta: false)
        #expect(throws: StreamDemuxerError.unexpectedMediaBeforeSession) {
            try d.feed(Data([0x68, 0x32, 0x36, 0x34, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 9]))
        }
    }
}

