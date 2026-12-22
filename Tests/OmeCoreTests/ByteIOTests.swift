import Foundation
import Testing
@testable import OmeCore

@Suite struct ByteIOTests {
    @Test func roundTripsBoundaryValues() throws {
        var w = ByteWriter()
        w.u8(0xff)
        w.u16(.max)
        w.i16(.min)
        w.u32(.max)
        w.i32(.min)
        w.u64(.max)
        w.u64(0)
        var r = ByteReader(w.data)
        #expect(try r.u8() == 0xff)
        #expect(try r.u16() == .max)
        #expect(try r.i16() == .min)
        #expect(try r.u32() == .max)
        #expect(try r.i32() == .min)
        #expect(try r.u64() == .max)
        #expect(try r.u64() == 0)
        #expect(r.remaining == 0)
    }

    @Test func writesBigEndian() {
        var w = ByteWriter()
        w.u32(0x01020304)
        #expect(w.data == Data([1, 2, 3, 4]))
    }

    @Test func truncatedReadThrows() {
        var r = ByteReader(Data([1, 2, 3]))
        #expect(throws: ByteReaderError.truncated) { try r.u32() }
    }
}
