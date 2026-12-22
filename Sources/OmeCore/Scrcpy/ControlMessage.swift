import Foundation

public struct Position: Sendable, Equatable {
    public var x: Int32
    public var y: Int32
    /// Video size the client believes is current; the server drops events whose size does not match.
    public var width: UInt16
    public var height: UInt16

    public init(x: Int32, y: Int32, width: UInt16, height: UInt16) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

public enum ControlMessage: Sendable, Equatable {
    case injectKeycode(action: UInt8, keycode: Int32, repeat: Int32, metaState: Int32)
    case injectText(String)
    case injectTouch(action: UInt8, pointerId: UInt64, position: Position, pressure: Float, actionButton: UInt32, buttons: UInt32)
    case injectScroll(position: Position, hScroll: Float, vScroll: Float, buttons: Int32)
    case backOrScreenOn(action: UInt8)
    case setClipboard(sequence: UInt64, paste: Bool, text: String)
    case setDisplayPower(on: Bool)
    case startApp(String)
    case resetVideo
    case resizeDisplay(width: UInt16, height: UInt16)
    case scanFile(String)

    public func serialized() -> Data {
        var w = ByteWriter()
        switch self {
        case let .injectKeycode(action, keycode, rep, meta):
            w.u8(0)
            w.u8(action)
            w.i32(keycode)
            w.i32(rep)
            w.i32(meta)
        case let .injectText(text):
            w.u8(1)
            Self.writeString(&w, text)
        case let .injectTouch(action, pointerId, position, pressure, actionButton, buttons):
            w.u8(2)
            w.u8(action)
            w.u64(pointerId)
            Self.writePosition(&w, position)
            w.u16(Self.unsignedFixedPoint(pressure))
            w.u32(actionButton)
            w.u32(buttons)
        case let .injectScroll(position, h, v, buttons):
            w.u8(3)
            Self.writePosition(&w, position)
            // scrcpy normalizes scroll amounts from [-16, 16] to [-1, 1] before the i16 fixed-point encoding.
            w.i16(Self.signedFixedPoint(h / 16))
            w.i16(Self.signedFixedPoint(v / 16))
            w.i32(buttons)
        case let .backOrScreenOn(action):
            w.u8(4)
            w.u8(action)
        case let .setClipboard(sequence, paste, text):
            w.u8(9)
            w.u64(sequence)
            w.u8(paste ? 1 : 0)
            Self.writeString(&w, text)
        case let .setDisplayPower(on):
            w.u8(10)
            w.u8(on ? 1 : 0)
        case let .startApp(name):
            w.u8(16)
            let bytes = Self.utf8Prefix(name, maxBytes: 255)
            w.u8(UInt8(bytes.count))
            w.bytes(bytes)
        case .resetVideo:
            w.u8(17)
        case let .resizeDisplay(width, height):
            w.u8(21)
            w.u16(width)
            w.u16(height)
        case let .scanFile(path):
            w.u8(22)
            Self.writeString(&w, path)
        }
        return w.data
    }

    private static func writeString(_ w: inout ByteWriter, _ s: String) {
        let bytes = Data(s.utf8)
        w.u32(UInt32(bytes.count))
        w.bytes(bytes)
    }

    private static func writePosition(_ w: inout ByteWriter, _ p: Position) {
        w.i32(p.x)
        w.i32(p.y)
        w.u16(p.width)
        w.u16(p.height)
    }

    private static func unsignedFixedPoint(_ f: Float) -> UInt16 {
        let clamped = min(max(f, 0), 1)
        let u = UInt32(clamped * 65536)
        return UInt16(min(u, 0xffff))
    }

    private static func signedFixedPoint(_ f: Float) -> Int16 {
        let clamped = min(max(f, -1), 1)
        let i = Int32(clamped * 32768)
        return Int16(min(i, 0x7fff))
    }

    private static func utf8Prefix(_ s: String, maxBytes: Int) -> Data {
        var out = Data()
        for scalar in s.unicodeScalars {
            let encoded = Data(String(scalar).utf8)
            if out.count + encoded.count > maxBytes { break }
            out.append(encoded)
        }
        return out
    }
}
