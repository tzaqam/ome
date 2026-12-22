import Foundation

public enum SoundOutput: String, Codable, Sendable {
    case mac
    case phone
}

/// Plugging a speaker or headphones into the phone moves its sound there, and unplugging brings it back to the Mac.
/// A choice made by hand holds until the next plug or unplug.
public struct SoundRoute: Codable, Equatable, Sendable {
    public private(set) var output: SoundOutput = .mac
    private var speaker = false

    public init() {}

    /// The phone reports the speaker on every reconnect; only a change counts as plugging or unplugging.
    public mutating func speakerChanged(connected: Bool) {
        guard connected != speaker else { return }
        speaker = connected
        output = connected ? .phone : .mac
    }

    public mutating func choose(_ output: SoundOutput) {
        self.output = output
    }
}

/// Each phone's route, kept across launches. UserDefaults is documented as thread-safe.
public struct SoundRoutes: @unchecked Sendable {
    private static let key = "soundRoutes"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public subscript(serial: String) -> SoundRoute {
        all[serial] ?? SoundRoute()
    }

    @discardableResult
    public func update(serial: String, _ change: (inout SoundRoute) -> Void) -> SoundRoute {
        var routes = all
        var route = routes[serial] ?? SoundRoute()
        change(&route)
        routes[serial] = route
        defaults.set(try? JSONEncoder().encode(routes), forKey: Self.key)
        return route
    }

    private var all: [String: SoundRoute] {
        guard let data = defaults.data(forKey: Self.key) else { return [:] }
        return (try? JSONDecoder().decode([String: SoundRoute].self, from: data)) ?? [:]
    }
}
