/// What the agent does after an unlock attempt. A stored PIN that just failed is forgotten before asking:
/// otherwise every reconnect would spend another wrong attempt, and Samsung can wipe the phone after 15.
public enum UnlockPolicy {
    public struct Decision: Equatable, Sendable {
        public let forgetStoredPin: Bool
        public let askUser: Bool

        public init(forgetStoredPin: Bool, askUser: Bool) {
            self.forgetStoredPin = forgetStoredPin
            self.askUser = askUser
        }
    }

    public static func next(after result: UnlockResult, hadStoredPin: Bool) -> Decision {
        switch result {
        case .stillLocked:
            return Decision(forgetStoredPin: hadStoredPin, askUser: true)
        case .needsPin:
            return Decision(forgetStoredPin: false, askUser: true)
        case .notLocked, .dismissedSwipe, .unlocked, .alreadyTried:
            return Decision(forgetStoredPin: false, askUser: false)
        }
    }
}
