import CoreGraphics

/// Turns a trackpad scroll gesture into a one-finger drag, so Android scrolls continuously and
/// computes its own fling on release; macOS momentum events are dropped for that reason.
/// The finger only goes down once the gesture has moved past Android's touch slop: a shorter one would arrive as a
/// tap, and on the dimmed area around a dialog a tap dismisses it.
public struct TrackpadScrollMapper: Sendable {
    public enum Phase: Sendable { case began, changed, ended, momentum }

    /// scrcpy's id for a generic finger (-2), distinct from the mouse pointer (-1).
    public static let pointerId = UInt64.max - 1

    /// Android's touch slop is 8 dp; the virtual display runs at 160 dpi, where a dp is one pixel.
    static let slop = 8.0

    private var start: Position?
    private var current: Position?
    private var pressed = false

    public init() {}

    public mutating func handle(_ phase: Phase, at start: Position?, deltaX: CGFloat, deltaY: CGFloat,
                                videoScale: CGFloat) -> [ControlMessage] {
        switch phase {
        case .began:
            guard let start else { return [] }
            self.start = start
            current = start
            pressed = false
            return []
        case .changed:
            guard let origin = self.start, var p = current else { return [] }
            p.x = clamp(p.x + Int32((deltaX * videoScale).rounded()), max: Int32(p.width) - 1)
            p.y = clamp(p.y + Int32((deltaY * videoScale).rounded()), max: Int32(p.height) - 1)
            current = p
            if pressed { return [touch(2, p, pressure: 1)] }
            guard hypot(Double(p.x - origin.x), Double(p.y - origin.y)) >= Self.slop else { return [] }
            pressed = true
            return [touch(0, origin, pressure: 1), touch(2, p, pressure: 1)]
        case .ended:
            defer {
                self.start = nil
                current = nil
                pressed = false
            }
            guard pressed, let p = current else { return [] }
            return [touch(1, p, pressure: 0)]
        case .momentum:
            return []
        }
    }

    private func touch(_ action: UInt8, _ p: Position, pressure: Float) -> ControlMessage {
        .injectTouch(action: action, pointerId: Self.pointerId, position: p, pressure: pressure, actionButton: 0, buttons: 0)
    }

    private func clamp(_ v: Int32, max upper: Int32) -> Int32 {
        Swift.max(0, Swift.min(v, upper))
    }
}
