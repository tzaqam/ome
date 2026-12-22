import CoreMedia
import Foundation
import Testing
@testable import OmeCore

@Suite struct AnnexBTests {
    static let sample = Data([0, 0, 0, 1, 0x67, 0xAA, 0, 0, 1, 0x68, 0xBB])

    @Test func splitsThreeAndFourByteStartCodes() {
        #expect(AnnexB.nalUnits(Self.sample) == [Data([0x67, 0xAA]), Data([0x68, 0xBB])])
    }

    @Test func toAVCCPrefixesLengths() {
        #expect(AnnexB.toAVCC(Self.sample) == Data([0, 0, 0, 2, 0x67, 0xAA, 0, 0, 0, 2, 0x68, 0xBB]))
    }

    @Test func formatDescriptionFromRealSPS() throws {
        let url = try #require(Bundle.module.url(forResource: "config-1920x1080", withExtension: "h264"))
        let nals = AnnexB.nalUnits(try Data(contentsOf: url))
        let sps = try #require(nals.first { $0.first.map { $0 & 0x1f } == 7 })
        let pps = try #require(nals.first { $0.first.map { $0 & 0x1f } == 8 })
        let format = try AnnexB.formatDescription(sps: sps, pps: pps)
        let dims = CMVideoFormatDescriptionGetDimensions(format)
        #expect(dims.width == 1920)
        #expect(dims.height == 1080)
    }
}
