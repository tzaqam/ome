import CoreGraphics
import Testing
@testable import OmeCore

@Suite struct TrackpadScrollTests {
    let finger = TrackpadScrollMapper.pointerId
    let start = Position(x: 100, y: 100, width: 1920, height: 1080)

    func touch(_ action: UInt8, _ x: Int32, _ y: Int32, pressure: Float) -> ControlMessage {
        .injectTouch(action: action, pointerId: finger, position: Position(x: x, y: y, width: 1920, height: 1080),
                     pressure: pressure, actionButton: 0, buttons: 0)
    }

    @Test func swipeBecomesFingerDrag() {
        var m = TrackpadScrollMapper()
        #expect(m.handle(.began, at: start, deltaX: 0, deltaY: 0, videoScale: 2).isEmpty)
        #expect(m.handle(.changed, at: start, deltaX: 5, deltaY: 10, videoScale: 2)
            == [touch(0, 100, 100, pressure: 1), touch(2, 110, 120, pressure: 1)])
        #expect(m.handle(.changed, at: start, deltaX: 0, deltaY: 1, videoScale: 2) == [touch(2, 110, 122, pressure: 1)])
        #expect(m.handle(.ended, at: start, deltaX: 0, deltaY: 0, videoScale: 2) == [touch(1, 110, 122, pressure: 0)])
    }

    @Test func gestureBelowTouchSlopSendsNothing() {
        var m = TrackpadScrollMapper()
        var sent = m.handle(.began, at: start, deltaX: 0, deltaY: 0, videoScale: 2)
        sent += m.handle(.changed, at: start, deltaX: 1, deltaY: 2, videoScale: 2)
        sent += m.handle(.changed, at: start, deltaX: -1, deltaY: 1, videoScale: 2)
        sent += m.handle(.ended, at: start, deltaX: 0, deltaY: 0, videoScale: 2)
        #expect(sent.isEmpty)
    }

    @Test func momentumIsIgnored() {
        var m = TrackpadScrollMapper()
        #expect(m.handle(.momentum, at: start, deltaX: 3, deltaY: 3, videoScale: 1).isEmpty)
    }

    @Test func dragIsClampedToVideo() {
        var m = TrackpadScrollMapper()
        _ = m.handle(.began, at: start, deltaX: 0, deltaY: 0, videoScale: 1)
        #expect(m.handle(.changed, at: start, deltaX: -500, deltaY: 5000, videoScale: 1)
            == [touch(0, 100, 100, pressure: 1), touch(2, 0, 1079, pressure: 1)])
    }

    @Test func changedWithoutBeganIsIgnored() {
        var m = TrackpadScrollMapper()
        #expect(m.handle(.changed, at: start, deltaX: 1, deltaY: 1, videoScale: 1).isEmpty)
        #expect(m.handle(.began, at: nil, deltaX: 0, deltaY: 0, videoScale: 1).isEmpty)
    }
}
