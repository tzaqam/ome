import Foundation

public protocol LoggingSession: Actor {
    var serverLog: AsyncStream<String> { get }
    var deviceMessages: AsyncStream<DeviceMessage> { get }
}

extension ScrcpySession: LoggingSession {}

public actor ReconnectingSession: StreamSession {
    public enum Phase: Equatable, Sendable { case connecting, streaming, waitingForDevice, failedToStart, appMissing }

    private let target: SessionTarget
    private let makeSession: @Sendable () -> any StreamSession & LoggingSession
    private let deviceIsReady: @Sendable () async -> Bool
    private let appIsInstalled: @Sendable () async -> Bool
    private let displayState: @Sendable (Int) async -> DisplayProbe.State
    private let pollInterval: Duration
    private let watchdogInterval: Duration
    private let backPoll: Duration
    private var displayId: Int?

    private let eventStream = AsyncStream<StreamEvent>.makeStream()
    private let stateStream = AsyncStream<ScrcpySession.State>.makeStream()
    private let phaseStream = AsyncStream<Phase>.makeStream()
    private let deviceMessageStream = AsyncStream<DeviceMessage>.makeStream(bufferingPolicy: .bufferingNewest(50))
    private let backReturnStream = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let guestStream = AsyncStream<DisplayProbe.Guest>.makeStream(bufferingPolicy: .bufferingNewest(1))
    private let inputBlockedStream = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))

    private var current: (any StreamSession & LoggingSession)?
    private var supervisor: Task<Void, Never>?
    private var lastPhase: Phase?
    private var lastResize: ControlMessage?
    private var captureStarted = false
    private var stopped = false

    public init(target: SessionTarget,
                makeSession: @escaping @Sendable () -> any StreamSession & LoggingSession,
                deviceIsReady: @escaping @Sendable () async -> Bool,
                appIsInstalled: @escaping @Sendable () async -> Bool = { true },
                displayState: @escaping @Sendable (Int) async -> DisplayProbe.State,
                pollInterval: Duration = .seconds(1),
                watchdogInterval: Duration = .seconds(2),
                backPoll: Duration = .milliseconds(100)) {
        self.target = target
        self.makeSession = makeSession
        self.deviceIsReady = deviceIsReady
        self.appIsInstalled = appIsInstalled
        self.displayState = displayState
        self.pollInterval = pollInterval
        self.watchdogInterval = watchdogInterval
        self.backPoll = backPoll
    }

    public var events: AsyncStream<StreamEvent> { eventStream.stream }
    public var stateChanges: AsyncStream<ScrcpySession.State> { stateStream.stream }
    public var phases: AsyncStream<Phase> { phaseStream.stream }
    public var deviceMessages: AsyncStream<DeviceMessage> { deviceMessageStream.stream }
    public var backReturns: AsyncStream<Void> { backReturnStream.stream }
    public var guests: AsyncStream<DisplayProbe.Guest> { guestStream.stream }
    public var inputBlocked: AsyncStream<Void> { inputBlockedStream.stream }

    public func start() async throws {
        guard supervisor == nil, !stopped else { return }
        supervisor = Task { await self.supervise() }
    }

    public func send(_ message: ControlMessage) async {
        if case .resizeDisplay = message {
            lastResize = message
            guard captureStarted else { return }
        }
        await current?.send(message)
        if case .backOrScreenOn(action: 1) = message { relaunchIfBackClosedApp() }
    }

    /// The app was showing until this "back", so a single read without it already means it left; the watchdog's
    /// slower double check would leave the window on the bare wallpaper for seconds. Polled briefly because Android
    /// takes a moment to move the task.
    private func relaunchIfBackClosedApp() {
        guard case let .app(package) = target, let displayId else { return }
        let probe = displayState
        let poll = backPoll
        Task {
            for _ in 0..<8 {
                try? await Task.sleep(for: poll)
                if stopped { return }
                if await !probe(displayId).hasApp {
                    backReturnStream.continuation.yield()
                    await current?.send(.startApp(package))
                    return
                }
            }
        }
    }

    private func setDisplayId(_ id: Int) { displayId = id }

    /// A new session starts at the default display size, and the window's size waits for its first packet:
    /// scrcpy 5.0.1 throws (NPE in NewDisplayCapture.requestResize) on a resize before capture starts.
    private func captureDidStart(on session: any StreamSession & LoggingSession) async {
        guard current.map({ $0 === session }) ?? false else { return }
        captureStarted = true
        if let lastResize { await session.send(lastResize) }
    }

    public func stop() async {
        guard !stopped else { return }
        stopped = true
        supervisor?.cancel()
        await current?.stop()
        current = nil
        stateStream.continuation.yield(.ended(reason: "cerrada"))
        stateStream.continuation.finish()
        eventStream.continuation.finish()
        phaseStream.continuation.finish()
        deviceMessageStream.continuation.finish()
        backReturnStream.continuation.finish()
        guestStream.continuation.finish()
        inputBlockedStream.continuation.finish()
    }

    private func supervise() async {
        while !stopped, !Task.isCancelled {
            guard await deviceIsReady() else {
                setPhase(.waitingForDevice)
                try? await Task.sleep(for: pollInterval)
                continue
            }
            guard await appIsInstalled() else {
                setPhase(.appMissing)
                try? await Task.sleep(for: pollInterval)
                continue
            }
            if stopped { return }
            setPhase(.connecting)
            let started = await runOneSession()
            if stopped { return }
            setPhase(started ? .waitingForDevice : .failedToStart)
            try? await Task.sleep(for: pollInterval)
        }
    }

    private func runOneSession() async -> Bool {
        let session = makeSession()
        current = session
        displayId = nil
        captureStarted = false
        let events = eventStream.continuation
        let forwardEvents = Task {
            var replayed = false
            for await event in await session.events {
                events.yield(event)
                if !replayed, case .session = event {
                    replayed = true
                    await self.captureDidStart(on: session)
                }
            }
        }
        let messages = deviceMessageStream.continuation
        let forwardMessages = Task {
            for await message in await session.deviceMessages { messages.yield(message) }
        }
        let states = await session.stateChanges
        do {
            try await session.start()
        } catch {
            await session.stop()
            forwardEvents.cancel()
            forwardMessages.cancel()
            current = nil
            return false
        }
        let watchdog = watchLog(of: session)
        for await state in states {
            if case .ended = state { break }
            if case .streaming = state { setPhase(.streaming) }
            if !stopped { stateStream.continuation.yield(state) }
        }
        watchdog.cancel()
        forwardEvents.cancel()
        forwardMessages.cancel()
        if current.map({ $0 === session }) ?? false { current = nil }
        return true
    }

    private func watchLog(of session: any StreamSession & LoggingSession) -> Task<Void, Never> {
        let blocked = inputBlockedStream.continuation
        let package: String? = if case let .app(package) = target { package } else { nil }
        return Task {
            let log = await session.serverLog
            await withTaskGroup(of: Void.self) { group in
                var reportedBlock = false
                var watching = false
                for await line in log {
                    if !reportedBlock, ManufacturerHints.isInputBlocked(serverLogLine: line) {
                        reportedBlock = true
                        blocked.yield()
                    }
                    if !watching, let package, let id = DisplayProbe.displayId(fromLogLine: line) {
                        watching = true
                        await self.setDisplayId(id)
                        group.addTask { await self.watchdog(session: session, package: package, displayId: id) }
                    }
                }
                group.cancelAll()
            }
        }
    }

    private func watchdog(session: any StreamSession & LoggingSession, package: String, displayId: Int) async {
        let guests = guestStream.continuation
        var misses = 0
        var reported: Int?
        while !Task.isCancelled {
            try? await Task.sleep(for: watchdogInterval)
            if Task.isCancelled { return }
            let state = await displayState(displayId)
            if let guest = state.guest, guest.rootTaskId != reported { guests.yield(guest) }
            reported = state.guest?.rootTaskId
            // Two empty reads in a row: one alone can be the app still starting.
            misses = state.hasApp ? 0 : misses + 1
            if misses >= 2 {
                misses = 0
                await session.send(.startApp(package))
            }
        }
    }

    private func setPhase(_ phase: Phase) {
        guard phase != lastPhase, !stopped else { return }
        lastPhase = phase
        phaseStream.continuation.yield(phase)
    }
}
