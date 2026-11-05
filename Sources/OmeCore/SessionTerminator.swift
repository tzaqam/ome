import AppKit
import Foundation

@MainActor
public final class SessionTerminator {
    public static let shared = SessionTerminator()

    private let timeout: Duration
    private var stops: [UUID: @Sendable () async -> Void] = [:]
    private var inFlight: [UUID: Task<Void, Never>] = [:]

    public init(timeout: Duration = .seconds(3)) {
        self.timeout = timeout
    }

    public func register(_ stop: @escaping @Sendable () async -> Void) -> UUID {
        let id = UUID()
        stops[id] = stop
        return id
    }

    public func unregister(_ id: UUID) {
        stops[id] = nil
    }

    /// Closing a window stops its session now; a quit that follows right after (last window closed)
    /// still waits for this stop to finish.
    public func stopNow(_ id: UUID) {
        guard let stop = stops.removeValue(forKey: id) else { return }
        inFlight[id] = Task {
            await stop()
            self.inFlight[id] = nil
        }
    }

    public func terminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        guard !stops.isEmpty || !inFlight.isEmpty else { return .terminateNow }
        Task {
            await stopAll()
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    public func stopAll() async {
        let pending = Array(stops.values)
        let running = Array(inFlight.values)
        stops.removeAll()
        let timeout = timeout
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let once = OnceFlag()
            Task {
                await withTaskGroup(of: Void.self) { group in
                    for stop in pending { group.addTask { await stop() } }
                    for task in running { group.addTask { await task.value } }
                }
                if once.claim() { continuation.resume() }
            }
            Task {
                try? await Task.sleep(for: timeout)
                if once.claim() { continuation.resume() }
            }
        }
    }
}
