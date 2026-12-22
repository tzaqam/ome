import Foundation

public enum VideoCodec: UInt32, Sendable {
    case h264 = 0x6832_3634
    case h265 = 0x6832_3635
    case av1 = 0x0061_7631
}

public enum AudioCodec: UInt32, Sendable {
    case raw = 0x0072_6177
    case opus = 0x6F70_7573
}

public enum StreamKind: Sendable {
    case video
    case audio
}

public enum StreamEvent: Equatable, Sendable {
    case deviceName(String)
    case codec(VideoCodec)
    case audioCodec(AudioCodec)
    /// The phone cannot capture audio (scrcpy codec id 0 = disabled, 1 = error); the session stays usable.
    case audioUnavailable
    case session(width: UInt32, height: UInt32, clientResized: Bool)
    case packet(pts: UInt64, isConfig: Bool, isKeyFrame: Bool, payload: Data)
}

public enum StreamDemuxerError: Error, Equatable {
    case unknownCodec(UInt32)
    case unexpectedMediaBeforeSession
    case invalidSessionSize
}

/// Parses the scrcpy 5.0.1 video socket: [dummy byte] [64-byte device name] codec id, then 12-byte records
/// that are either session packets (MSB set) or media packet headers followed by their payload.
public struct StreamDemuxer {
    private enum Stage { case dummy, name, codec, records, done }

    static let deviceNameLength = 64

    static func deviceName(_ raw: Data) -> String {
        String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
    }
    private static let headerLength = 12
    private static let configFlag: UInt64 = 1 << 62
    private static let keyFrameFlag: UInt64 = 1 << 61
    private static let ptsMask: UInt64 = (1 << 61) - 1

    private var stage: Stage
    private let kind: StreamKind
    private let expectDeviceMeta: Bool
    private var buffer = Data()
    private var sawSession = false

    public init(kind: StreamKind = .video, expectDummyByte: Bool, expectDeviceMeta: Bool) {
        self.kind = kind
        self.expectDeviceMeta = expectDeviceMeta
        stage = expectDummyByte ? .dummy : (expectDeviceMeta ? .name : .codec)
    }

    public mutating func feed(_ chunk: Data) throws -> [StreamEvent] {
        buffer.append(chunk)
        var events: [StreamEvent] = []
        while let event = try next() {
            if let event { events.append(event) }
        }
        return events
    }

    /// Returns nil when more bytes are needed, `.some(nil)` when a stage was consumed without an event.
    private mutating func next() throws -> StreamEvent?? {
        switch stage {
        case .dummy:
            guard take(1) != nil else { return nil }
            stage = expectDeviceMeta ? .name : .codec
            return .some(nil)
        case .name:
            guard let raw = take(Self.deviceNameLength) else { return nil }
            stage = .codec
            return .deviceName(Self.deviceName(raw))
        case .codec:
            guard let raw = take(4) else { return nil }
            var r = ByteReader(raw)
            let id = try r.u32()
            stage = .records
            if kind == .audio {
                if id == 0 || id == 1 {
                    stage = .done
                    return .audioUnavailable
                }
                guard let codec = AudioCodec(rawValue: id) else { throw StreamDemuxerError.unknownCodec(id) }
                return .audioCodec(codec)
            }
            guard let codec = VideoCodec(rawValue: id) else { throw StreamDemuxerError.unknownCodec(id) }
            return .codec(codec)
        case .done:
            buffer.removeAll()
            return nil
        case .records:
            guard buffer.count >= Self.headerLength else { return nil }
            let header = buffer.prefix(Self.headerLength)
            // Audio streams carry no session packets (scrcpy 5.0.1), only media packets.
            if kind == .video, header[header.startIndex] & 0x80 != 0 {
                _ = take(Self.headerLength)
                var r = ByteReader(header)
                let flags = try r.u32()
                let width = try r.u32()
                let height = try r.u32()
                guard width > 0, height > 0 else { throw StreamDemuxerError.invalidSessionSize }
                sawSession = true
                return .session(width: width, height: height, clientResized: flags & 1 != 0)
            }
            guard sawSession || kind == .audio else { throw StreamDemuxerError.unexpectedMediaBeforeSession }
            var r = ByteReader(header)
            let ptsAndFlags = try r.u64()
            let size = Int(try r.u32())
            guard buffer.count >= Self.headerLength + size else { return nil }
            _ = take(Self.headerLength)
            let payload = Data(take(size) ?? Data())
            return .packet(
                pts: ptsAndFlags & Self.ptsMask,
                isConfig: ptsAndFlags & Self.configFlag != 0,
                isKeyFrame: ptsAndFlags & Self.keyFrameFlag != 0,
                payload: payload
            )
        }
    }

    private mutating func take(_ n: Int) -> Data? {
        guard buffer.count >= n else { return nil }
        let out = Data(buffer.prefix(n))
        buffer.removeFirst(n)
        return out
    }
}
