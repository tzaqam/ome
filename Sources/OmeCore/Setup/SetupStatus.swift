import Foundation

public enum PhoneState: Equatable, Sendable {
    case missing, unauthorized, ready(String)

    public static func from(_ devices: [AdbDevice], preferred: String? = nil) -> PhoneState {
        if let phone = DevicePicker.pick(devices, preferred: preferred) { return .ready(phone.model ?? phone.serial) }
        return devices.contains { $0.isLocal && $0.state == "unauthorized" } ? .unauthorized : .missing
    }
}

extension PhoneState {
    public static func from(_ devices: [AdbDevice], bound: String?, preferred: String? = nil) -> PhoneState {
        guard let bound else { return from(devices, preferred: preferred) }
        guard let device = devices.first(where: { $0.serial == bound }) else { return .missing }
        switch device.state {
        case "device": return .ready(device.model ?? device.serial)
        case "unauthorized": return .unauthorized
        default: return .missing
        }
    }
}

public struct PhoneSearch: Sendable {
    private static let patience: TimeInterval = 5
    private var missingSince: Date?

    public init() {}

    public mutating func expired(phone: PhoneState, firstUse: Bool, at now: Date) -> Bool {
        guard phone == .missing else {
            missingSince = nil
            return false
        }
        let since = missingSince ?? now
        missingSince = since
        return firstUse && now.timeIntervalSince(since) >= Self.patience
    }
}

public enum SetupStep: CaseIterable, Sendable {
    case adb, phone, companion, notifications

    public var title: String {
        switch self {
        case .adb: "adb"
        case .phone: tr("Teléfono", "Phone")
        case .companion: tr("App de apoyo", "Companion app")
        case .notifications: tr("Notificaciones", "Notifications")
        }
    }
}

public enum StepState: Equatable, Sendable {
    case done, waiting, failed(String)
}

public enum CompanionState: Equatable, Sendable {
    case waiting, installing, linked, failed(String)
}

public struct SetupStatus: Equatable, Sendable {
    public var adbFound: Bool
    public var phone: PhoneState
    public var companion: CompanionState
    public var phoneSearchExpired = false
    public var macNotifications: Bool?

    public init(adbFound: Bool, phone: PhoneState, companion: CompanionState, macNotifications: Bool?) {
        self.adbFound = adbFound
        self.phone = phone
        self.companion = companion
        self.macNotifications = macNotifications
    }

    public func state(of step: SetupStep) -> StepState {
        switch step {
        case .adb:
            return adbFound ? .done : .failed(tr("Instala adb: brew install android-platform-tools", "Install adb: brew install android-platform-tools"))
        case .phone:
            guard adbFound else { return .waiting }
            switch phone {
            case .ready: return .done
            case .unauthorized: return .failed(tr("Autoriza esta Mac en el teléfono", "Authorize this Mac on the phone"))
            case .missing: return phoneSearchExpired ? .failed(tr("Activa la depuración USB", "Turn on USB debugging")) : .waiting
            }
        case .companion:
            guard state(of: .phone) == .done else { return .waiting }
            switch companion {
            case .waiting, .installing: return .waiting
            case .linked: return .done
            case let .failed(reason): return .failed(reason)
            }
        case .notifications:
            switch macNotifications {
            case true?: return .done
            case false?: return .failed(tr("Notificaciones desactivadas", "Notifications off"))
            case nil: return .waiting
            }
        }
    }

    public var isComplete: Bool { [.adb, .phone, .companion].allSatisfy { state(of: $0) == .done } }

    public static let bridgeSteps: [SetupStep] = [.adb, .phone, .companion]

    public var bridgeProgress: Double {
        let ready = Self.bridgeSteps.prefix { state(of: $0) == .done }.count
        return ready == Self.bridgeSteps.count ? 1 : Double(ready) / Double(Self.bridgeSteps.count + 1)
    }

    public var blockingError: String? {
        for step in SetupStep.allCases {
            if case let .failed(message) = state(of: step) { return message }
        }
        return nil
    }

    public var phoneName: String? {
        if case let .ready(name) = phone { return name }
        return nil
    }
}
