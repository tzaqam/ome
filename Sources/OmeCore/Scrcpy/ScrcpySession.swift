import Foundation

public actor ScrcpySession {
    public enum State: Equatable, Sendable {
        case starting
        case streaming(deviceName: String)
        case ended(reason: String)
    }

    private static let connectAttempts = 50
    private static let connectRetryDelay: Duration = .milliseconds(100)

    private let adb: Adb
    private let serial: String
    private let options: ServerOptions
    private let serverJar: URL
    private let portAllocator: @Sendable () -> UInt16
    private let forwardRegistry: ForwardRegistry?

    private let eventStream = AsyncStream<StreamEvent>.makeStream()
    private let stateStream = AsyncStream<State>.makeStream()
    private let logStream = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(200))
    private let deviceMessageStream = AsyncStream<DeviceMessage>.makeStream(bufferingPolicy: .bufferingNewest(50))

    private var port: UInt16?
    private var process: RunningProcess?
    private var video: TCPConnection?
    private var control: TCPConnection?
    private var readTask: Task<Void, Never>?
    private var controlTask: Task<Void, Never>?
    private var appStarted = false
    private var ended = false

    public init(adb: Adb, serial: String, options: ServerOptions, serverJar: URL,
                portAllocator: @escaping @Sendable () -> UInt16 = ScrcpySession.freePort,
                forwardRegistry: ForwardRegistry? = nil) {
        self.adb = adb
        self.serial = serial
        self.options = options
        self.serverJar = serverJar
        self.portAllocator = portAllocator
        self.forwardRegistry = forwardRegistry
    }

    public var events: AsyncStream<StreamEvent> { eventStream.stream }
    public var stateChanges: AsyncStream<State> { stateStream.stream }
    public var serverLog: AsyncStream<String> { logStream.stream }
    public var deviceMessages: AsyncStream<DeviceMessage> { deviceMessageStream.stream }

    public func start() async throws {
        stateStream.continuation.yield(.starting)
        do {
            // Apps on virtual displays stay black while the phone dozes; KEYCODE_WAKEUP is a no-op when awake.
            _ = try await adb.shell(serial: serial, ["input", "keyevent", "224"])
            try checkNotStopped()
            try await adb.push(serial: serial, local: serverJar, remote: options.remoteJarPath)
            try checkNotStopped()
            let port = portAllocator()
            self.port = port
            try await adb.forward(serial: serial, localPort: port, socketName: options.socketName)
            if ended {
                // stop() already ran while the forward was being created, so it could not remove it.
                try? await adb.removeForward(serial: serial, localPort: port)
                throw TCPConnectionError.closed
            }
            try? forwardRegistry?.record(serial: serial, port: port, pid: ProcessInfo.processInfo.processIdentifier)

            let process = try adb.spawnShell(serial: serial, options.appProcessCommand())
            self.process = process
            let log = logStream.continuation
            Task {
                for await line in process.stdoutLines { log.yield(line) }
                log.finish()
            }
            Task { [weak self] in
                let status = await process.waitUntilExit()
                await self?.stop(reason: "el servidor terminó (\(status))")
            }

            let first = try await connectVideo(port: port)
            try checkNotStopped()
            let control: TCPConnection
            if options.hasMediaSocket {
                video = first
                control = TCPConnection(port: port)
                self.control = control
                try await control.connect()
                try checkNotStopped()
            } else {
                control = first
                self.control = control
            }

            if let video {
                readTask = Task { [weak self] in await self?.readVideo(video) }
            }
            if options.target == .service {
                let messages = deviceMessageStream.continuation
                // Without a media socket the device name comes first on the control socket.
                let readsName = video == nil
                controlTask = Task { [weak self] in
                    var buffer = Data()
                    var named = !readsName
                    while !Task.isCancelled, let chunk = try? await control.receive() {
                        buffer.append(chunk)
                        if !named {
                            guard buffer.count >= StreamDemuxer.deviceNameLength else { continue }
                            named = true
                            await self?.handle(.deviceName(StreamDemuxer.deviceName(buffer.prefix(StreamDemuxer.deviceNameLength))))
                            buffer.removeFirst(StreamDemuxer.deviceNameLength)
                        }
                        do {
                            while let message = try DeviceMessage.parse(&buffer) {
                                messages.yield(message)
                            }
                        } catch {
                            // An unknown message type would otherwise stay at the front and block everything after it.
                            buffer.removeAll()
                        }
                    }
                    if readsName { await self?.stop(reason: "control cerrado") }
                }
            }
        } catch {
            await stop(reason: "no se pudo iniciar: \(error)")
            video?.cancel()
            control?.cancel()
            throw error
        }
    }

    /// `stop()` can run while `start()` is suspended; anything created after that point must not survive.
    private func checkNotStopped() throws {
        if ended { throw TCPConnectionError.closed }
    }

    public func send(_ message: ControlMessage) async {
        guard !ended, let control else { return }
        do {
            try await control.send(message.serialized())
        } catch {
            await stop(reason: "control: \(error)")
        }
    }

    public func stop() async {
        await stop(reason: "cerrada")
    }

    private func stop(reason: String) async {
        guard !ended else { return }
        ended = true
        readTask?.cancel()
        controlTask?.cancel()
        video?.cancel()
        control?.cancel()
        process?.terminate()
        stateStream.continuation.yield(.ended(reason: reason))
        stateStream.continuation.finish()
        eventStream.continuation.finish()
        deviceMessageStream.continuation.finish()
        if let port {
            try? await adb.removeForward(serial: serial, localPort: port)
            forwardRegistry?.remove(port: port)
        }
    }

    /// With a forward tunnel, TCP connect succeeds as soon as adb listens, even before the server does;
    /// the dummy byte is the real signal that the server accepted the video socket.
    private func connectVideo(port: UInt16) async throws -> TCPConnection {
        var lastError: Error = TCPConnectionError.closed
        for _ in 0..<Self.connectAttempts {
            if ended { throw TCPConnectionError.closed }
            let connection = TCPConnection(port: port)
            do {
                try await connection.connect()
                _ = try await connection.receive(maximumLength: 1)
                return connection
            } catch {
                lastError = error
                connection.cancel()
                try await Task.sleep(for: Self.connectRetryDelay)
            }
        }
        throw lastError
    }

    private func readVideo(_ video: TCPConnection) async {
        let kind: StreamKind = options.target == .service ? .audio : .video
        var demuxer = StreamDemuxer(kind: kind, expectDummyByte: false, expectDeviceMeta: true)
        do {
            while !Task.isCancelled {
                let chunk = try await video.receive()
                for event in try demuxer.feed(chunk) {
                    await handle(event)
                }
            }
        } catch {
            await stop(reason: "video: \(error)")
        }
    }

    private func handle(_ event: StreamEvent) async {
        switch event {
        case let .deviceName(name):
            stateStream.continuation.yield(.streaming(deviceName: name))
        case .session where !appStarted && !options.startApp.isEmpty:
            appStarted = true
            await send(.startApp(options.startApp))
        default:
            break
        }
        eventStream.continuation.yield(event)
    }

    public static func freePort() -> UInt16 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return 27183 }
        defer { close(fd) }
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_addr.s_addr = inet_addr("127.0.0.1")
        addr.sin_port = 0
        var len = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafeMutablePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(fd, $0, len) == 0 && getsockname(fd, $0, &len) == 0
            }
        }
        return bound ? UInt16(bigEndian: addr.sin_port) : 27183
    }
}
