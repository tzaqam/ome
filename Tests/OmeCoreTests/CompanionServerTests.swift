import Foundation
import Network
import Testing
@testable import OmeCore

final class LineClient: @unchecked Sendable {
    let connection: NWConnection
    private let received = AsyncStream<Data>.makeStream()

    init(port: UInt16) async throws {
        connection = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
        let ready = AsyncStream<Void>.makeStream()
        connection.stateUpdateHandler = { if case .ready = $0 { ready.continuation.yield() } }
        connection.start(queue: .global())
        for await _ in ready.stream { break }
        receive()
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, done, _ in
            if let data, !data.isEmpty { self?.received.continuation.yield(data) }
            if !done { self?.receive() }
        }
    }

    func send(_ data: Data) async {
        await withCheckedContinuation { c in
            connection.send(content: data, completion: .contentProcessed { _ in c.resume() })
        }
    }

    func firstBytes(_ count: Int) async -> Data {
        var out = Data()
        for await chunk in received.stream {
            out.append(chunk)
            if out.count >= count { break }
        }
        return out
    }
}

@Suite(.timeLimit(.minutes(1))) struct CompanionServerTests {
    func startServer() async throws -> (CompanionServer, UInt16) {
        let port = ScrcpySession.freePort()
        let server = CompanionServer(port: port)
        try await server.start()
        try await Task.sleep(for: .milliseconds(100))
        return (server, port)
    }

    @Test func receivesSplitLines() async throws {
        let (server, port) = try await startServer()
        let messages = await server.messages
        let client = try await LineClient(port: port)
        let hello = CompanionMessage.hello(version: 1, appVersion: 2).encodedLine()
        let third = hello.count / 3
        await client.send(hello.prefix(third))
        try await Task.sleep(for: .milliseconds(30))
        await client.send(hello.dropFirst(third).prefix(third))
        try await Task.sleep(for: .milliseconds(30))
        await client.send(hello.dropFirst(2 * third) + CompanionMessage.notificationRemoved(key: "k").encodedLine())
        var got: [CompanionMessage] = []
        for await m in messages {
            got.append(m)
            if got.count == 2 { break }
        }
        #expect(got == [.hello(version: 1, appVersion: 2), .notificationRemoved(key: "k")])
        await server.stop()
    }

    @Test func sendsToClient() async throws {
        let (server, port) = try await startServer()
        let connections = await server.connections
        let client = try await LineClient(port: port)
        for await connected in connections where connected { break }
        await server.send(.listApps)
        let expected = CompanionMessage.listApps.encodedLine()
        #expect(await client.firstBytes(expected.count) == expected)
        await server.stop()
    }

    @Test func newClientReplacesOld() async throws {
        let (server, port) = try await startServer()
        let connections = await server.connections
        let first = try await LineClient(port: port)
        try await Task.sleep(for: .milliseconds(100))
        let second = try await LineClient(port: port)
        var seen: [Bool] = []
        for await c in connections {
            seen.append(c)
            if seen.count == 3 { break }
        }
        #expect(seen == [true, false, true])
        await server.send(.listApps)
        let expected = CompanionMessage.listApps.encodedLine()
        #expect(await second.firstBytes(expected.count) == expected)
        _ = first
        await server.stop()
    }

    @Test func skipsBadLines() async throws {
        let (server, port) = try await startServer()
        let messages = await server.messages
        let client = try await LineClient(port: port)
        await client.send(CompanionMessage.listApps.encodedLine() + Data("basura\n".utf8)
            + CompanionMessage.notificationRemoved(key: "z").encodedLine())
        var got: [CompanionMessage] = []
        for await m in messages {
            got.append(m)
            if got.count == 2 { break }
        }
        #expect(got == [.listApps, .notificationRemoved(key: "z")])
        await server.stop()
    }
}
