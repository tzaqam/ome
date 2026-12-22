import Foundation

/// Mirror of the text typed into the phone since the caret last moved. The press-and-hold accent menu reads
/// the letter before the caret and then asks to replace it, which the phone can only do with backspaces.
public struct TypedRun: Sendable {
    private static let limit = 256

    public private(set) var text = ""

    public init() {}

    public var selectedRange: NSRange { NSRange(location: text.utf16.count, length: 0) }

    public mutating func insert(_ string: String, replacing range: NSRange) -> Int {
        let current = text as NSString
        var deletions = 0
        if range.location != NSNotFound, range.length > 0, NSMaxRange(range) == current.length {
            deletions = current.substring(with: range).count
            text = current.replacingCharacters(in: range, with: string)
        } else {
            text += string
        }
        if text.utf16.count > Self.limit { text = string }
        return deletions
    }

    public mutating func deleteBackward() {
        if !text.isEmpty { text.removeLast() }
    }

    public mutating func reset() { text = "" }

    public func substring(_ range: NSRange) -> String {
        let current = text as NSString
        let clamped = NSIntersectionRange(range, NSRange(location: 0, length: current.length))
        return current.substring(with: clamped)
    }
}
