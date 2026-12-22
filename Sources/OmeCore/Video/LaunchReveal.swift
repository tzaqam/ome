import Foundation

/// Decides when a new window's video may be shown, so Android's open animation (the app zooming in on its display)
/// does not play inside it. Encoded frame size tells the phases apart: an empty display changes nothing and encodes
/// to a few hundred bytes, the animation repaints everything and encodes to tens of kilobytes.
public struct LaunchReveal: Sendable {
    static let contentFrameBytes = 4_096
    static let contentKeyFrameBytes = 20_000
    static let settleMs = 250
    static let maxWaitMs = 3_000

    private var firstFrame: Int?
    private var lastContent: Int?

    public init() {}

    public init(armedAt ms: Int) {
        firstFrame = ms
    }

    public mutating func frame(at ms: Int, bytes: Int, isKey: Bool) {
        if firstFrame == nil { firstFrame = ms }
        if bytes > (isKey ? Self.contentKeyFrameBytes : Self.contentFrameBytes) { lastContent = ms }
    }

    public func shouldReveal(at ms: Int) -> Bool {
        guard let firstFrame else { return false }
        if ms - firstFrame >= Self.maxWaitMs { return true }
        guard let lastContent else { return false }
        return ms - lastContent >= Self.settleMs
    }
}
