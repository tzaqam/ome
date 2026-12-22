import Testing
@testable import OmeCore

@Suite struct NotificationFeedTests {
    func note(_ key: String, _ text: String = "hola", package: String = "com.whatsapp") -> PhoneNotification {
        PhoneNotification(key: key, package: package, app: "WhatsApp", title: "Ana", text: text, postTime: 1)
    }

    @Test func showsNew() {
        var feed = NotificationFeed()
        #expect(feed.handle(.notificationPosted(note("k1"))) == [.show(note("k1"))])
    }

    @Test func dedupesSameContent() {
        var feed = NotificationFeed()
        _ = feed.handle(.notificationPosted(note("k1")))
        #expect(feed.handle(.notificationPosted(note("k1"))).isEmpty)
    }

    @Test func replacesUpdated() {
        var feed = NotificationFeed()
        _ = feed.handle(.notificationPosted(note("k1")))
        #expect(feed.handle(.notificationPosted(note("k1", "hola 2"))) == [.show(note("k1", "hola 2"))])
    }

    @Test func removesShown() {
        var feed = NotificationFeed()
        _ = feed.handle(.notificationPosted(note("k1")))
        #expect(feed.handle(.notificationRemoved(key: "k1")) == [.remove(key: "k1")])
        #expect(feed.handle(.notificationPosted(note("k1"))) == [.show(note("k1"))])
    }

    @Test func ignoresRemovalOfUnknown() {
        var feed = NotificationFeed()
        #expect(feed.handle(.notificationRemoved(key: "nope")).isEmpty)
    }

    @Test func mutedProducesNothing() {
        var feed = NotificationFeed(muted: ["com.whatsapp"])
        #expect(feed.handle(.notificationPosted(note("k1"))).isEmpty)
    }

    @Test func syncRemovesKeysNoLongerActive() {
        var feed = NotificationFeed()
        _ = feed.handle(.notificationPosted(note("k1")))
        _ = feed.handle(.notificationPosted(note("k2")))
        #expect(feed.handle(.sync(activeKeys: ["k2"])) == [.remove(key: "k1")])
        #expect(feed.handle(.sync(activeKeys: ["k2"])).isEmpty)
    }

    @Test func seededKeysAreNotShownAgain() {
        var feed = NotificationFeed()
        feed.seed(deliveredKeys: ["k1"])
        #expect(feed.handle(.notificationPosted(note("k1"))).isEmpty)
        #expect(feed.handle(.notificationPosted(note("k1", "nuevo texto"))) == [.show(note("k1", "nuevo texto"))])
        #expect(feed.handle(.notificationRemoved(key: "k1")) == [.remove(key: "k1")])
    }
}
