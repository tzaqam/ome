import CoreGraphics
import Foundation

public final class ResizeDebouncer: @unchecked Sendable {
    private let delay: Duration
    private let alignment: Int
    private let send: @Sendable (UInt16, UInt16) -> Void
    private let lock = NSLock()
    private var pending: Task<Void, Never>?

    public init(delay: Duration = .milliseconds(250), alignment: Int = 8,
                send: @escaping @Sendable (UInt16, UInt16) -> Void) {
        self.delay = delay
        self.alignment = alignment
        self.send = send
    }

    public func windowDidResize(to size: CGSize, backingScale: CGFloat) {
        let width = Self.align(Int(size.width * backingScale), to: alignment, minimum: 320)
        let height = Self.align(Int(size.height * backingScale), to: alignment, minimum: 240)
        let delay = delay
        let send = send
        lock.withLock {
            pending?.cancel()
            pending = Task {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled else { return }
                send(UInt16(width), UInt16(height))
            }
        }
    }

    private static func align(_ value: Int, to alignment: Int, minimum: Int) -> Int {
        min(max(value / alignment * alignment, minimum), Int(UInt16.max) / alignment * alignment)
    }
}
