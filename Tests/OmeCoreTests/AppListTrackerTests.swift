import Testing
@testable import OmeCore

struct FetchFailed: Error {}

@Suite struct AppListTrackerTests {
    let chrome = AndroidApp(name: "Chrome", package: "com.android.chrome", isSystem: true)

    @Test func retriesAfterFailedFetch() async {
        var tracker = AppListTracker()
        var calls = 0
        let first = await tracker.update(serial: "R58") { calls += 1; throw FetchFailed() }
        #expect(first == nil)
        let second = await tracker.update(serial: "R58") { calls += 1; return [chrome] }
        #expect(second == [chrome])
        #expect(calls == 2)
    }

    @Test func doesNotRefetchSameSerial() async {
        var tracker = AppListTracker()
        var calls = 0
        _ = await tracker.update(serial: "R58") { calls += 1; return [chrome] }
        let again = await tracker.update(serial: "R58") { calls += 1; return [chrome] }
        #expect(again == nil)
        #expect(calls == 1)
    }

    @Test func refetchesAfterDisconnect() async {
        var tracker = AppListTracker()
        var calls = 0
        _ = await tracker.update(serial: "R58") { calls += 1; return [chrome] }
        _ = await tracker.update(serial: nil) { calls += 1; return [] }
        _ = await tracker.update(serial: "R58") { calls += 1; return [chrome] }
        #expect(calls == 2)
    }
}
