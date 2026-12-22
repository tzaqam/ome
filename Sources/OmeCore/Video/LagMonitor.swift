import Foundation

/// Tells real lag from a phone that simply has nothing new to show. Android sends no frames while the screen is
/// still, so how many frames arrive means nothing; lag is frames arriving later and later, by enough to notice.
public struct LagMonitor: Sendable {
    private static let delayLimit: TimeInterval = 0.5
    private static let sustained: TimeInterval = 2
    private static let delayMemory: TimeInterval = 10

    /// Arrival minus presentation time. The phone's clock and the Mac's do not match, so only its growth over the
    /// smallest recent value is the delay.
    private var offsets: [(at: TimeInterval, offset: TimeInterval)] = []
    private var highSince: TimeInterval?
    private var lastFrame: TimeInterval?

    public init() {}

    public mutating func frameArrived(pts: UInt64, at now: TimeInterval) {
        offsets.append((now, now - Double(pts) / 1_000_000))
        if let stale = offsets.firstIndex(where: { $0.at >= now - Self.delayMemory }), stale > 0 {
            offsets.removeFirst(stale)
        }
        let delay = offsets.last!.offset - offsets.map(\.offset).min()!
        highSince = delay > Self.delayLimit ? (highSince ?? now) : nil
        lastFrame = now
    }

    public func isLagging(at now: TimeInterval) -> Bool {
        guard let highSince, let lastFrame else { return false }
        return now - lastFrame < Self.sustained && now - highSince > Self.sustained
    }
}

public enum LagCulprit: String, Equatable, Sendable {
    case phone, connection, mac

    public static func culprit(phoneBusy: Double?, thermal: Int?, macThermal: ProcessInfo.ThermalState) -> LagCulprit {
        if (phoneBusy ?? 0) > 0.85 || (thermal ?? 0) >= 2 { return .phone }
        if macThermal == .serious || macThermal == .critical { return .mac }
        return .connection
    }

    public func message(for app: String) -> String {
        switch self {
        case .phone: tr("\(app) va lento por el teléfono", "\(app) is slow because of the phone")
        case .connection: tr("\(app) va lento por la conexión", "\(app) is slow because of the connection")
        case .mac: tr("\(app) va lento por la Mac", "\(app) is slow because of the Mac")
        }
    }
}
