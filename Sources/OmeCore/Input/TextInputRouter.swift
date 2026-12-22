public enum TextInputRouter {
    public struct Step: Equatable, Sendable {
        public let message: ControlMessage
        public let delay: Duration

        public init(message: ControlMessage, delay: Duration) {
            self.message = message
            self.delay = delay
        }
    }

    static let restoreDelay: Duration = .milliseconds(300)

    /// scrcpy's INJECT_TEXT only types what the device KeyCharacterMap can produce, so accents and emoji
    /// are silently dropped; those go through a clipboard paste, then the previous clipboard is restored
    /// (the Mac's, which the agent keeps in sync with the phone's).
    public static func steps(for text: String, clipboardSequence: UInt64, restoring previous: String?) -> [Step] {
        let printableASCII = text.unicodeScalars.allSatisfy { (0x20...0x7e).contains($0.value) }
        if printableASCII {
            return [Step(message: .injectText(text), delay: .zero)]
        }
        var steps = [Step(message: .setClipboard(sequence: clipboardSequence, paste: true, text: text), delay: .zero)]
        if let previous {
            steps.append(Step(message: .setClipboard(sequence: 0, paste: false, text: previous), delay: restoreDelay))
        }
        return steps
    }
}
