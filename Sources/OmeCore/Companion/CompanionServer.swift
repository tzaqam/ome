import Foundation
import Network

/// Only the latest client is kept: Android rebinding the listener creates a new connection.
public actor CompanionServer {
    private static let maxLine = 16 << 20

    private let port: UInt16
    private let queue = DispatchQueue(label: "ome.companion")
    private var listener: NWListener?
    private var client: NWConnection?
    private var newestAccepted = 0
    private let arrivals = ArrivalCounter()
    private let messageStream = AsyncStream<CompanionMessage>.makeStream()
    private let connectionStream = AsyncStream<Bool>.makeStream()

    public init(port: UInt16 = 27199) {
        self.port = port
    }

    public var messages: AsyncStream<CompanionMessage> { messageStream.stream }
    public var connections: AsyncStream<Bool> { connectionStream.stream }

    public func start() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!)
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params)
        // Each accept hops to the actor through its own Task, and those may run out of order; the arrival number
        // taken here on the serial listener queue keeps "newest client wins" true.
        let arrivals = arrivals
        listener.newConnectionHandler = { [weak self] connection in
            let arrival = arrivals.next()
            Task { await self?.accept(connection, arrival: arrival) }
        }
        // The port can be busy for a moment (a previous agent still exiting); retry instead of staying deaf.
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed = state else { return }
            Task {
                try? await Task.sleep(for: .seconds(2))
                try? await self?.restartListener()
            }
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func restartListener() throws {
        listener?.cancel()
        listener = nil
        try start()
    }

    public func send(_ message: CompanionMessage) async {
        guard let client else { return }
        client.send(content: message.encodedLine(), completion: .contentProcessed { _ in })
    }

    public func disconnectClient() {
        dropClient()
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        dropClient()
        messageStream.continuation.finish()
        connectionStream.continuation.finish()
    }

    private func accept(_ connection: NWConnection, arrival: Int) {
        guard arrival > newestAccepted else {
            connection.cancel()
            return
        }
        newestAccepted = arrival
        dropClient()
        client = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                Task { await self?.clientEnded(connection) }
            default:
                break
            }
        }
        connection.start(queue: queue)
        connectionStream.continuation.yield(true)
        // Chunks go through one stream consumed by one task, so lines are parsed in arrival order.
        let (chunks, continuation) = AsyncStream<Data>.makeStream()
        Self.receive(on: connection, into: continuation)
        Task {
            var buffer = Data()
            // Where the newline search resumes: the multi-MB apps line arrives in 64 KB chunks, and rescanning
            // the whole buffer on every chunk would be quadratic.
            var scanned = 0
            for await chunk in chunks {
                buffer.append(chunk)
                while let newline = buffer[(buffer.startIndex + scanned)...].firstIndex(of: 0x0a) {
                    let line = Data(buffer[buffer.startIndex..<newline])
                    buffer.removeSubrange(buffer.startIndex...newline)
                    scanned = 0
                    self.deliver(line)
                }
                scanned = buffer.count
                if buffer.count > Self.maxLine {
                    buffer.removeAll()
                    scanned = 0
                }
            }
            self.clientEnded(connection)
        }
    }

    private nonisolated static func receive(on connection: NWConnection, into continuation: AsyncStream<Data>.Continuation) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { data, _, done, error in
            if let data, !data.isEmpty { continuation.yield(data) }
            if done || error != nil {
                continuation.finish()
            } else {
                receive(on: connection, into: continuation)
            }
        }
    }

    private func deliver(_ line: Data) {
        guard !line.isEmpty, let message = try? CompanionMessage.decode(line: line) else { return }
        messageStream.continuation.yield(message)
    }

    private func clientEnded(_ connection: NWConnection) {
        guard client === connection else { return }
        dropClient()
    }

    private func dropClient() {
        guard let client else { return }
        self.client = nil
        client.cancel()
        connectionStream.continuation.yield(false)
    }
}

private final class ArrivalCounter: @unchecked Sendable {
    private var count = 0

    /// Only called from the listener's serial queue.
    func next() -> Int {
        count += 1
        return count
    }
}
