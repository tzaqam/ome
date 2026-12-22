import Foundation
import Testing
@testable import OmeCore

@Suite struct CompanionRetryTests {
    @Test func retriesBackOffAndCap() {
        var r = CompanionRetry()
        let t0 = Date(timeIntervalSince1970: 0)
        #expect(r.shouldTry(at: t0))
        r.failed(at: t0)
        #expect(!r.shouldTry(at: t0 + 29))
        #expect(r.shouldTry(at: t0 + 30))
        r.failed(at: t0 + 30)
        #expect(!r.shouldTry(at: t0 + 89))
        #expect(r.shouldTry(at: t0 + 90))
        r.failed(at: t0 + 90)
        r.failed(at: t0 + 210)
        #expect(!r.shouldTry(at: t0 + 329))
        #expect(r.shouldTry(at: t0 + 330))
    }

    @Test func resetAllowsAnImmediateTry() {
        var r = CompanionRetry()
        r.failed(at: .now)
        r.reset()
        #expect(r.shouldTry(at: .now))
    }
}
