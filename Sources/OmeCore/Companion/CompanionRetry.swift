import Foundation

public struct CompanionRetry: Sendable {
    public static let helloTimeout: TimeInterval = 15
    private static let waits: [TimeInterval] = [30, 60, 120]

    private var failures = 0
    private var nextTry = Date.distantPast

    public init() {}

    public func shouldTry(at now: Date) -> Bool { now >= nextTry }

    public mutating func failed(at now: Date) {
        nextTry = now + Self.waits[min(failures, Self.waits.count - 1)]
        failures += 1
    }

    public mutating func reset() {
        failures = 0
        nextTry = .distantPast
    }
}
