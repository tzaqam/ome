import Foundation
import Network

enum TCPConnectionError: Error {
    case closed
    case failed(String)
}

final class TCPConnection: @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "ome.tcp")

    init(port: UInt16) {
        let params = NWParameters.tcp
        if let tcp = params.defaultProtocolStack.transportProtocol as? NWProtocolTCP.Options {
            tcp.noDelay = true
        }
        connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: params)
    }

    func connect() async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let once = OnceFlag()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if once.claim() { continuation.resume() }
                case let .failed(error), let .waiting(error):
                    if once.claim() { continuation.resume(throwing: TCPConnectionError.failed("\(error)")) }
                case .cancelled:
                    if once.claim() { continuation.resume(throwing: TCPConnectionError.closed) }
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func receive(maximumLength: Int = 1 << 16) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive(minimumIncompleteLength: 1, maximumLength: maximumLength) { data, _, _, error in
                if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if let error {
                    continuation.resume(throwing: TCPConnectionError.failed("\(error)"))
                } else {
                    continuation.resume(throwing: TCPConnectionError.closed)
                }
            }
        }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: TCPConnectionError.failed("\(error)"))
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func cancel() {
        connection.cancel()
    }
}

final class OnceFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.withLock {
            defer { done = true }
            return !done
        }
    }
}
