import Foundation

public enum MenuBarBadge: Equatable, Sendable {
    case normal, dimmed, attention

    public static func `for`(_ status: SetupStatus) -> MenuBarBadge {
        let broken = SetupStatus.bridgeSteps.contains {
            if case .failed = status.state(of: $0) { return true }
            return false
        }
        if broken { return .attention }
        return status.phone == .missing ? .dimmed : .normal
    }
}
