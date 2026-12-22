import CoreGraphics

public struct CoordinateMapper: Sendable {
    public let viewSize: CGSize
    public let videoSize: CGSize

    public init(viewSize: CGSize, videoSize: CGSize) {
        self.viewSize = viewSize
        self.videoSize = videoSize
    }

    /// `p` is in AppKit view coordinates (origin bottom-left); the video is aspect-fit and centered.
    public func position(forViewPoint p: CGPoint) -> Position? {
        guard let (x, y) = videoPoint(p), x >= 0, y >= 0, x <= videoSize.width, y <= videoSize.height else { return nil }
        return makePosition(x, y)
    }

    /// For drags and releases: a press that started inside the video must be able to end outside it.
    public func clampedPosition(forViewPoint p: CGPoint) -> Position? {
        guard let (x, y) = videoPoint(p) else { return nil }
        return makePosition(x, y)
    }

    private func videoPoint(_ p: CGPoint) -> (CGFloat, CGFloat)? {
        guard videoSize.width > 0, videoSize.height > 0, viewSize.width > 0, viewSize.height > 0 else { return nil }
        let scale = min(viewSize.width / videoSize.width, viewSize.height / videoSize.height)
        let drawn = CGSize(width: videoSize.width * scale, height: videoSize.height * scale)
        let origin = CGPoint(x: (viewSize.width - drawn.width) / 2, y: (viewSize.height - drawn.height) / 2)
        return ((p.x - origin.x) / scale, (drawn.height - (p.y - origin.y)) / scale)
    }

    private func makePosition(_ x: CGFloat, _ y: CGFloat) -> Position {
        Position(
            x: Int32(min(max(x, 0), videoSize.width - 1).rounded(.down)),
            y: Int32(min(max(y, 0), videoSize.height - 1).rounded(.down)),
            width: UInt16(videoSize.width),
            height: UInt16(videoSize.height)
        )
    }
}
