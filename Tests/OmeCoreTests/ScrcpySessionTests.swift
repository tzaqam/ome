import Foundation
import Network
import Testing
@testable import OmeCore

/// Plays the phone side of an `adb forward` tunnel: the first accepted connection is the video socket,
/// the second is the control socket.
final class FakePhone: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "fake-phone")
    private let lock = NSLock()
    private var connections: [NWConnection] = []
    private let controlBytes = AsyncStream<Data>.makeStream()
    var handshake: Data
    var closeVideoAfterHandshake = false

    init(handshake: Data) throws {
        self.handshake = handshake
        listener = try NWListener(using: .tcp, on: .any)
    }

    func start() async -> UInt16 {
        let ready = AsyncStream<UInt16>.makeStream()
        listener.stateUpdateHandler = { [listener] state in
            if case .ready = state { ready.continuation.yield(listener.port!.rawValue) }
        }
        listener.newConnectionHandler = { [weak self] c in self?.accept(c) }
        listener.start(queue: queue)
        for await port in ready.stream { return port }
        return 0
    }

    private func accept(_ c: NWConnection) {
        let index: Int = lock.withLock {
            connections.append(c)
            return connections.count - 1
        }
        c.start(queue: queue)
        if index == 0 {
            c.send(content: handshake, completion: .contentProcessed { [weak self] _ in
                if self?.closeVideoAfterHandshake == true {
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { c.cancel() }
                }
            })
        } else {
            receiveControl(c)
        }
    }

    private func receiveControl(_ c: NWConnection) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, done, _ in
            if let data, !data.isEmpty { self?.controlBytes.continuation.yield(data) }
            if !done { self?.receiveControl(c) }
        }
    }

    func firstControlBytes(count: Int) async -> Data {
        var buffer = Data()
        for await chunk in controlBytes.stream {
            buffer.append(chunk)
            if buffer.count >= count { break }
        }
        return buffer
    }

    func stop() {
        listener.cancel()
        lock.withLock { connections.forEach { $0.cancel() } }
    }
}

@Suite(.timeLimit(.minutes(1))) struct ScrcpySessionTests {
    let exe = URL(fileURLWithPath: "/opt/homebrew/bin/adb")
    let jar = URL(fileURLWithPath: "/tmp/scrcpy-server")

    func makeSession(runner: FakeRunner, port: UInt16) -> ScrcpySession {
        let options = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .app("com.android.settings"))
        return ScrcpySession(adb: Adb(executable: exe, runner: runner), serial: "RZ8T00TEST1",
                             options: options, serverJar: jar, portAllocator: { port })
    }

    func waitForEnded(_ session: ScrcpySession) async -> [ScrcpySession.State] {
        var seen: [ScrcpySession.State] = []
        for await state in await session.stateChanges {
            seen.append(state)
            if case .ended = state { break }
        }
        return seen
    }

    @Test func startSequenceAndStartApp() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        let session = makeSession(runner: runner, port: port)
        try await session.start()

        let expected = ControlMessage.startApp("com.android.settings").serialized()
        #expect(await phone.firstControlBytes(count: expected.count) == expected)

        let calls = runner.calls
        #expect(calls[0] == ["-s", "RZ8T00TEST1", "shell", "input", "keyevent", "224"])
        #expect(calls[1] == ["-s", "RZ8T00TEST1", "push", "/tmp/scrcpy-server", "/data/local/tmp/ome-scrcpy-0000abcd.jar"])
        #expect(calls[2] == ["-s", "RZ8T00TEST1", "forward", "tcp:\(port)", "localabstract:scrcpy_0000abcd"])
        #expect(calls[3].prefix(4) == ["-s", "RZ8T00TEST1", "shell", "CLASSPATH=/data/local/tmp/ome-scrcpy-0000abcd.jar"])
        await session.stop()
    }

    @Test func stopsCleanlyOnSocketEOF() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        phone.closeVideoAfterHandshake = true
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        let session = makeSession(runner: runner, port: port)
        try await session.start()

        let states = await waitForEnded(session)
        #expect(states.contains(.streaming(deviceName: "SM-G975F")))
        let removal = ["-s", "RZ8T00TEST1", "forward", "--remove", "tcp:\(port)"]
        for _ in 0..<50 where !runner.calls.contains(removal) {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(runner.calls.contains(removal))
        #expect(runner.process.terminated)
    }

    /// Without audio or video the server's only socket is control, and it carries the dummy byte and the device name.
    @Test func serviceWithoutSoundListensOnTheControlSocket() async throws {
        let clipboard = Data([0x00, 0x00, 0x00, 0x00, 0x03, 0x41, 0x42, 0x43])
        let phone = try FakePhone(handshake: Data([0x00]) + StreamDemuxerTests.name("SM-G975F") + clipboard)
        let port = await phone.start()
        defer { phone.stop() }
        var options = ServerOptions(scid: 0x0000abcd, displaySize: (0, 0), target: .service)
        options.playsSoundOnMac = false
        let session = ScrcpySession(adb: Adb(executable: exe, runner: FakeRunner()), serial: "RZ8T00TEST1",
                                    options: options, serverJar: jar, portAllocator: { port })
        try await session.start()

        for await state in await session.stateChanges where state != .starting {
            #expect(state == .streaming(deviceName: "SM-G975F"))
            break
        }
        for await message in await session.deviceMessages {
            #expect(message == .clipboard("ABC"))
            break
        }
        await session.stop()
    }

    @Test func stopIsIdempotent() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let session = makeSession(runner: FakeRunner(), port: port)
        try await session.start()
        await session.stop()
        await session.stop()
        let ended = await waitForEnded(session).filter { if case .ended = $0 { true } else { false } }
        #expect(ended.count == 1)
    }

    @Test func serverProcessExitEndsSession() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        let session = makeSession(runner: runner, port: port)
        try await session.start()
        runner.process.finish(status: 1)
        let states = await waitForEnded(session)
        #expect(states.last.map { if case .ended = $0 { true } else { false } } == true)
    }

    @Test func stopDuringStartupLeavesNothingRunning() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        runner.blockOn = "localabstract:scrcpy_0000abcd"
        let session = makeSession(runner: runner, port: port)
        let starting = Task { try await session.start() }
        await runner.waitUntilBlocked()
        await session.stop()
        runner.releaseBlocked()
        await #expect(throws: (any Error).self) { try await starting.value }
        #expect(!runner.calls.contains { $0.contains("app_process") })
    }

    @Test func endedIsReportedEvenIfAdbCleanupHangs() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        phone.closeVideoAfterHandshake = true
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        runner.blockOn = "--remove"
        let session = makeSession(runner: runner, port: port)
        try await session.start()
        let sawEnded = SentSizes()
        Task {
            _ = await waitForEnded(session)
            sawEnded.append(1, 1)
        }
        try await Task.sleep(for: .seconds(2))
        #expect(sawEnded.values.count == 1)
        runner.releaseBlocked()
    }

    @Test func mainScreenSendsNoStartApp() async throws {
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let options = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .mainScreen)
        let session = ScrcpySession(adb: Adb(executable: exe, runner: FakeRunner()), serial: "RZ8T00TEST1",
                                    options: options, serverJar: jar, portAllocator: { port })
        try await session.start()
        let received = Task { await phone.firstControlBytes(count: 1) }
        try await Task.sleep(for: .milliseconds(500))
        received.cancel()
        #expect(await received.value.isEmpty)
        await session.stop()
    }

    @Test func stopDuringForwardRemovesTunnel() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("fw-\(UUID().uuidString)")
        let registry = ForwardRegistry(directory: dir)
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let runner = FakeRunner()
        runner.blockOn = "localabstract:scrcpy_0000abcd"
        let options = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .app("x"))
        let session = ScrcpySession(adb: Adb(executable: exe, runner: runner), serial: "RZ8T00TEST1",
                                    options: options, serverJar: jar, portAllocator: { port }, forwardRegistry: registry)
        let starting = Task { try await session.start() }
        await runner.waitUntilBlocked()
        await session.stop()
        runner.releaseBlocked()
        await #expect(throws: (any Error).self) { try await starting.value }
        let calls = runner.calls.map { $0.joined(separator: " ") }
        let forwardIndex = try #require(calls.firstIndex { $0.contains("localabstract:scrcpy_0000abcd") })
        #expect(calls[(forwardIndex + 1)...].contains { $0.contains("forward --remove tcp:\(port)") })
        let leftovers = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        #expect(leftovers.isEmpty)
    }
}
