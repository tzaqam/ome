import Foundation

/// Sends values one at a time, in the order they were handed over. A `Task` per value may run out of order, which
/// for touch moves makes Android compute a wrong fling velocity.
public final class OrderedSender<Value: Sendable>: Sendable {
    private enum Item: Sendable {
        case value(Value)
        case marker(CheckedContinuation<Void, Never>)
    }

    private let continuation: AsyncStream<Item>.Continuation

    public init(_ deliver: @escaping @Sendable (Value) async -> Void) {
        let (stream, continuation) = AsyncStream<Item>.makeStream()
        self.continuation = continuation
        Task {
            for await item in stream {
                switch item {
                case let .value(value): await deliver(value)
                case let .marker(done): done.resume()
                }
            }
        }
    }

    public func send(_ value: Value) {
        continuation.yield(.value(value))
    }

    public func drain() async {
        await withCheckedContinuation { done in
            if case .terminated = continuation.yield(.marker(done)) { done.resume() }
        }
    }

    public func finish() {
        continuation.finish()
    }
}
