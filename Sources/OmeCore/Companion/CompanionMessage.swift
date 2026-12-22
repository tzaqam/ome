import Foundation

public struct PhoneNotification: Equatable, Sendable, Codable {
    public let key: String
    public let package: String
    public let app: String
    public let title: String
    public let text: String
    public let postTime: Int64

    public init(key: String, package: String, app: String, title: String, text: String, postTime: Int64) {
        self.key = key
        self.package = package
        self.app = app
        self.title = title
        self.text = text
        self.postTime = postTime
    }
}

public struct CompanionApp: Equatable, Sendable, Codable {
    public let package: String
    public let name: String
    public let isSystem: Bool
    public let iconPNG: Data?
    /// The PNG is an adaptive icon drawn edge to edge, without the phone's mask; the Mac applies its own shape.
    public let iconFullBleed: Bool?
    /// The launcher activity's `screenOrientation`; companions before version 11 do not send it.
    public let orientation: Int?

    public init(package: String, name: String, isSystem: Bool, iconPNG: Data?, iconFullBleed: Bool? = nil,
                orientation: Int? = nil) {
        self.package = package
        self.name = name
        self.isSystem = isSystem
        self.iconPNG = iconPNG
        self.iconFullBleed = iconFullBleed
        self.orientation = orientation
    }

    private enum CodingKeys: String, CodingKey {
        case package, name, isSystem, iconFullBleed, orientation
        case iconPNG = "icon"
    }
}

public enum CompanionMessageError: Error, Equatable {
    case unknownType(String)
}

/// One JSON object per line between the phone companion and the Mac (protocol version 1).
public enum CompanionMessage: Equatable, Sendable {
    case hello(version: Int, appVersion: Int)
    case notificationPosted(PhoneNotification)
    case notificationRemoved(key: String)
    case apps([CompanionApp])
    case listApps
    /// Keys still active on the phone, sent after every reconnect; the Mac drops whatever is not listed.
    case sync(activeKeys: [String])
    /// The phone's music volume, sent only where it also sets how loud the Mac plays the phone (Android 13+).
    case volume(level: Int, max: Int)
    case setVolume(level: Int)
    /// Whether a speaker or headphones are plugged into the phone, sent on every reconnect and on every change.
    case speaker(connected: Bool)
    case playOn(SoundOutput)

    public static let protocolVersion = 1

    private struct Wire: Codable {
        var type: String
        var version: Int?
        var appVersion: Int?
        var notification: PhoneNotification?
        var key: String?
        var apps: [CompanionApp]?
        var keys: [String]?
        var level: Int?
        var max: Int?
        var connected: Bool?
        var output: SoundOutput?
    }

    public static func decode(line: Data) throws -> CompanionMessage {
        let wire = try JSONDecoder().decode(Wire.self, from: line)
        switch wire.type {
        case "hello":
            return .hello(version: wire.version ?? 0, appVersion: wire.appVersion ?? 0)
        case "notificationPosted":
            guard let n = wire.notification else { throw CompanionMessageError.unknownType(wire.type) }
            return .notificationPosted(n)
        case "notificationRemoved":
            return .notificationRemoved(key: wire.key ?? "")
        case "apps":
            return .apps(wire.apps ?? [])
        case "listApps":
            return .listApps
        case "sync":
            return .sync(activeKeys: wire.keys ?? [])
        case "volume":
            return .volume(level: wire.level ?? 0, max: wire.max ?? 0)
        case "setVolume":
            return .setVolume(level: wire.level ?? 0)
        case "speaker":
            return .speaker(connected: wire.connected ?? false)
        case "playOn":
            return .playOn(wire.output ?? .mac)
        default:
            throw CompanionMessageError.unknownType(wire.type)
        }
    }

    public func encodedLine() -> Data {
        let wire: Wire
        switch self {
        case let .hello(version, appVersion):
            wire = Wire(type: "hello", version: version, appVersion: appVersion)
        case let .notificationPosted(n):
            wire = Wire(type: "notificationPosted", notification: n)
        case let .notificationRemoved(key):
            wire = Wire(type: "notificationRemoved", key: key)
        case let .apps(apps):
            wire = Wire(type: "apps", apps: apps)
        case .listApps:
            wire = Wire(type: "listApps")
        case let .sync(keys):
            wire = Wire(type: "sync", keys: keys)
        case let .volume(level, max):
            wire = Wire(type: "volume", level: level, max: max)
        case let .setVolume(level):
            wire = Wire(type: "setVolume", level: level)
        case let .speaker(connected):
            wire = Wire(type: "speaker", connected: connected)
        case let .playOn(output):
            wire = Wire(type: "playOn", output: output)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var data = (try? encoder.encode(wire)) ?? Data()
        data.append(0x0a)
        return data
    }
}
