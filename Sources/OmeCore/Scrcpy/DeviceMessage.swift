import Foundation

/// Messages the scrcpy server sends back on the control socket (scrcpy 5.0.1 DeviceMessageWriter).
public enum DeviceMessage: Equatable, Sendable {
    case clipboard(String)
    case ackClipboard(sequence: UInt64)

    public enum ParseError: Error { case unknownType(UInt8) }

    /// Consumes one message from the front of `data`; nil (and nothing consumed) when it is still incomplete.
    public static func parse(_ data: inout Data) throws -> DeviceMessage? {
        var reader = ByteReader(data)
        guard let type = try? reader.u8() else { return nil }
        switch type {
        case 0:
            guard let length = try? reader.u32(), let text = try? reader.bytes(Int(length)) else { return nil }
            data.removeFirst(5 + Int(length))
            return .clipboard(String(decoding: text, as: UTF8.self))
        case 1:
            guard let sequence = try? reader.u64() else { return nil }
            data.removeFirst(9)
            return .ackClipboard(sequence: sequence)
        default:
            throw ParseError.unknownType(type)
        }
    }
}
