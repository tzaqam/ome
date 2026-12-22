import Foundation

enum ByteReaderError: Error, Equatable {
    case truncated
}

struct ByteReader {
    private let data: Data
    private var offset: Int

    init(_ data: Data) {
        self.data = data
        self.offset = data.startIndex
    }

    var remaining: Int { data.endIndex - offset }

    mutating func u8() throws -> UInt8 { try read(UInt8.self) }
    mutating func u16() throws -> UInt16 { try read(UInt16.self) }
    mutating func i16() throws -> Int16 { try read(Int16.self) }
    mutating func u32() throws -> UInt32 { try read(UInt32.self) }
    mutating func i32() throws -> Int32 { try read(Int32.self) }
    mutating func u64() throws -> UInt64 { try read(UInt64.self) }

    mutating func bytes(_ n: Int) throws -> Data {
        guard remaining >= n else { throw ByteReaderError.truncated }
        defer { offset += n }
        return data[offset..<offset + n]
    }

    private mutating func read<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let chunk = try bytes(MemoryLayout<T>.size)
        return chunk.reduce(T.zero) { ($0 << 8) | T($1) }
    }
}
