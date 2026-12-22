import Foundation

struct ByteWriter {
    var data = Data()

    mutating func u8(_ v: UInt8) { data.append(v) }
    mutating func u16(_ v: UInt16) { append(v.bigEndian) }
    mutating func i16(_ v: Int16) { append(v.bigEndian) }
    mutating func u32(_ v: UInt32) { append(v.bigEndian) }
    mutating func i32(_ v: Int32) { append(v.bigEndian) }
    mutating func u64(_ v: UInt64) { append(v.bigEndian) }
    mutating func bytes(_ d: Data) { data.append(d) }

    private mutating func append<T: FixedWidthInteger>(_ v: T) {
        withUnsafeBytes(of: v) { data.append(contentsOf: $0) }
    }
}
