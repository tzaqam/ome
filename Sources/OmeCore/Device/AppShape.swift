import CoreGraphics

public enum AppShape: String, Sendable {
    case portrait, landscape, free

    /// `orientation` is the activity's `screenOrientation` (Android's `ActivityInfo.SCREEN_ORIENTATION_*`).
    public init(orientation: Int) {
        switch orientation {
        case 1, 7, 9, 12: self = .portrait
        case 0, 6, 8, 11: self = .landscape
        default: self = .free
        }
    }

    public var windowSize: CGSize {
        self == .landscape ? CGSize(width: 1280, height: 720) : CGSize(width: 390, height: 844)
    }

    /// A locked app widened past its proportions gets letterboxed by Android, so its window keeps them.
    public var keepsProportions: Bool { self != .free }

    /// The virtual display's first size, in pixels, so the app does not start sideways before the window's size
    /// reaches the phone.
    public var displaySize: (width: Int, height: Int) {
        self == .landscape ? (1920, 1080) : (1080, 2336)
    }
}
