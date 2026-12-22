/// Turns companion messages into what the Mac should show, dropping repeats: the companion resends every
/// active notification after each reconnect, and apps re-post the same notification when it updates.
public struct NotificationFeed: Sendable {
    public enum Action: Equatable, Sendable {
        case show(PhoneNotification)
        case remove(key: String)
    }

    public var muted: Set<String>
    private var shown: [String: PhoneNotification] = [:]
    /// Already in Notification Center from before this run; content unknown, so the first repost is skipped.
    private var seeded: Set<String> = []

    public init(muted: Set<String> = []) {
        self.muted = muted
    }

    public mutating func seed(deliveredKeys: Set<String>) {
        seeded.formUnion(deliveredKeys)
    }

    public mutating func handle(_ message: CompanionMessage) -> [Action] {
        switch message {
        case let .notificationPosted(notification):
            guard !muted.contains(notification.package) else { return [] }
            if seeded.remove(notification.key) != nil {
                shown[notification.key] = notification
                return []
            }
            if let previous = shown[notification.key],
               previous.title == notification.title, previous.text == notification.text {
                return []
            }
            shown[notification.key] = notification
            return [.show(notification)]
        case let .notificationRemoved(key):
            let wasShown = shown.removeValue(forKey: key) != nil
            let wasSeeded = seeded.remove(key) != nil
            return wasShown || wasSeeded ? [.remove(key: key)] : []
        case let .sync(activeKeys):
            let active = Set(activeKeys)
            let gone = Set(shown.keys).union(seeded).subtracting(active)
            for key in gone {
                shown[key] = nil
                seeded.remove(key)
            }
            return gone.sorted().map { .remove(key: $0) }
        case .hello, .apps, .listApps, .volume, .setVolume, .speaker, .playOn:
            return []
        }
    }
}
