import Testing
@testable import OmeCore

/// Frame sizes measured on a cold start of Settings on a Galaxy Tab S7: 400-byte frames while the display is empty,
/// 6-63 KB frames during Android's open animation, then small frames once the app is still.
@Suite struct LaunchRevealTests {
    @Test func emptyDisplayStaysHidden() {
        var reveal = LaunchReveal()
        reveal.frame(at: 0, bytes: 8192, isKey: true)
        for ms in stride(from: 40, through: 1500, by: 60) { reveal.frame(at: ms, bytes: 400, isKey: false) }
        #expect(!reveal.shouldReveal(at: 1500))
    }

    @Test func revealsOnceTheOpenAnimationSettles() {
        var reveal = LaunchReveal()
        reveal.frame(at: 0, bytes: 8192, isKey: true)
        reveal.frame(at: 1400, bytes: 400, isKey: false)
        for (ms, bytes) in [(1517, 16272), (1580, 63872), (1700, 20960), (1803, 13184)] {
            reveal.frame(at: ms, bytes: bytes, isKey: false)
        }
        reveal.frame(at: 1901, bytes: 1952, isKey: false)
        #expect(!reveal.shouldReveal(at: 1950))
        #expect(reveal.shouldReveal(at: 2060))
    }

    @Test func appAlreadyOpenShowsRightAway() {
        var reveal = LaunchReveal()
        reveal.frame(at: 0, bytes: 90_000, isKey: true)
        #expect(!reveal.shouldReveal(at: 100))
        #expect(reveal.shouldReveal(at: 260))
    }

    @Test func neverWaitsMoreThanThreeSeconds() {
        var reveal = LaunchReveal()
        reveal.frame(at: 0, bytes: 8192, isKey: true)
        #expect(!reveal.shouldReveal(at: 2900))
        #expect(reveal.shouldReveal(at: 3000))
    }

    @Test func nothingBeforeTheFirstFrame() {
        #expect(!LaunchReveal().shouldReveal(at: 5000))
    }

    @Test func armedRevealIsCappedEvenWithoutFrames() {
        let reveal = LaunchReveal(armedAt: 10_000)
        #expect(!reveal.shouldReveal(at: 10_500))
        #expect(reveal.shouldReveal(at: 13_000))
    }
}
