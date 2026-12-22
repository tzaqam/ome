import Foundation
import Testing
@testable import OmeCore

actor FakeStreamSession: StreamSession, LoggingSession {
    private let eventStream = AsyncStream<StreamEvent>.makeStream()
    private let stateStream = AsyncStream<ScrcpySession.State>.makeStream()
    private let logStream = AsyncStream<String>.makeStream()
    private(set) var sent: [ControlMessage] = []
    private var ended = false
    let failsToStart: Bool

    init(failsToStart: Bool = false) { self.failsToStart = failsToStart }

    var events: AsyncStream<StreamEvent> { eventStream.stream }
    var stateChanges: AsyncStream<ScrcpySession.State> { stateStream.stream }
    var serverLog: AsyncStream<String> { logStream.stream }
    var deviceMessages: AsyncStream<DeviceMessage> { AsyncStream { $0.finish() } }

    func start() async throws {
        if failsToStart { throw AdbError.notFound }
        stateStream.continuation.yield(.starting)
        stateStream.continuation.yield(.streaming(deviceName: "SM-G975F"))
    }

    func send(_ message: ControlMessage) async { sent.append(message) }

    func stop() async { end() }

    func emit(_ event: StreamEvent) { eventStream.continuation.yield(event) }
    func log(_ line: String) { logStream.continuation.yield(line) }

    func end() {
        guard !ended else { return }
        ended = true
        stateStream.continuation.yield(.ended(reason: "fake"))
        stateStream.continuation.finish()
        eventStream.continuation.finish()
        logStream.continuation.finish()
    }
}

final class Scripted<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [T]
    private let last: T
    init(_ values: [T], then last: T) {
        self.values = values
        self.last = last
    }
    func next() -> T { lock.withLock { values.isEmpty ? last : values.removeFirst() } }
}

final class SessionFactory: @unchecked Sendable {
    private let lock = NSLock()
    private var _made: [FakeStreamSession] = []
    var made: [FakeStreamSession] { lock.withLock { _made } }
    let failsToStart: Bool
    init(failsToStart: Bool = false) { self.failsToStart = failsToStart }
    func make() -> any StreamSession & LoggingSession {
        let s = FakeStreamSession(failsToStart: failsToStart)
        lock.withLock { _made.append(s) }
        return s
    }
}

@Suite(.timeLimit(.minutes(1))) struct ReconnectingSessionTests {
    func makeSession(target: SessionTarget = .app("com.x"), factory: SessionFactory,
                     ready: Scripted<Bool> = Scripted([], then: true),
                     activity: Scripted<Bool> = Scripted([], then: true),
                     probed: SentSizes = SentSizes(),
                     guest: Scripted<DisplayProbe.Guest?> = Scripted([], then: nil),
                     installed: Scripted<Bool> = Scripted([], then: true)) -> ReconnectingSession {
        ReconnectingSession(
            target: target,
            makeSession: { factory.make() },
            deviceIsReady: { ready.next() },
            appIsInstalled: { installed.next() },
            displayState: { _ in
                probed.append(0, 0)
                return DisplayProbe.State(hasApp: activity.next(), guest: guest.next())
            },
            pollInterval: .milliseconds(20),
            watchdogInterval: .milliseconds(20)
        )
    }

    func waitFor(_ condition: () async -> Bool) async throws {
        for _ in 0..<250 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        Issue.record("timed out")
        // Stops the test here: what follows awaits streams that would never end.
        throw CancellationError()
    }

    @Test func reconnectsWhenDeviceReturns() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory, ready: Scripted([true, false, false], then: true))
        let phases = Task { () -> [ReconnectingSession.Phase] in
            var seen: [ReconnectingSession.Phase] = []
            for await p in await session.phases {
                seen.append(p)
                if seen.count == 5 { break }
            }
            return seen
        }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        try await Task.sleep(for: .milliseconds(50))
        await factory.made[0].end()
        try await waitFor { factory.made.count == 2 }
        #expect(await phases.value == [.connecting, .streaming, .waitingForDevice, .connecting, .streaming])
        await session.stop()
    }

    @Test func waitsForAPhoneThatHasTheApp() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory, installed: Scripted([false, false], then: true))
        let phases = Task { () -> [ReconnectingSession.Phase] in
            var seen: [ReconnectingSession.Phase] = []
            for await p in await session.phases {
                seen.append(p)
                if seen.count == 3 { break }
            }
            return seen
        }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        #expect(await phases.value == [.appMissing, .connecting, .streaming])
        await session.stop()
    }

    @Test func eventsContinueAcrossSessions() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory)
        let received = Task { () -> [StreamEvent] in
            var seen: [StreamEvent] = []
            for await e in await session.events {
                seen.append(e)
                if seen.count == 2 { break }
            }
            return seen
        }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].emit(.codec(.h264))
        await factory.made[0].end()
        try await waitFor { factory.made.count == 2 }
        await factory.made[1].emit(.codec(.h265))
        #expect(await received.value == [.codec(.h264), .codec(.h265)])
        await session.stop()
    }

    @Test func stopDoesNotReconnect() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory)
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await session.stop()
        var ended = 0
        for await state in await session.stateChanges {
            if case .ended = state { ended += 1 }
        }
        try await Task.sleep(for: .milliseconds(100))
        #expect(ended == 1)
        #expect(factory.made.count == 1)
    }

    @Test func watchdogRelaunchesAfterTwoEmptyReads() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory, activity: Scripted([true, false, false], then: true))
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log("[server] INFO: New display: 1920x1080/160 (id=44)")
        try await waitFor { await factory.made[0].sent.contains(.startApp("com.x")) }
        try await Task.sleep(for: .milliseconds(150))
        #expect(await factory.made[0].sent.filter { $0 == .startApp("com.x") }.count == 1)
        await session.stop()
    }

    @Test func backThatClosesTheAppRelaunchesItRightAway() async throws {
        let factory = SessionFactory()
        let session = ReconnectingSession(
            target: .app("com.x"), makeSession: { factory.make() }, deviceIsReady: { true },
            displayState: { _ in .init(hasApp: false, guest: nil) }, pollInterval: .milliseconds(20), watchdogInterval: .seconds(30),
            backPoll: .milliseconds(20))
        let returns = Task { for await _ in await session.backReturns { return true }; return false }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log("[server] INFO: New display: 1920x1080/160 (id=44)")
        // A back sent before the session has read the display from the log is ignored, so it is repeated.
        try await waitFor {
            await session.send(.backOrScreenOn(action: 0))
            await session.send(.backOrScreenOn(action: 1))
            return await factory.made[0].sent.contains(.startApp("com.x"))
        }
        #expect(await returns.value)
        await session.stop()
    }

    @Test func guestOnTheDisplayIsReportedOnce() async throws {
        let factory = SessionFactory()
        let tool = DisplayProbe.Guest(rootTaskId: 7, package: "com.tool")
        let session = makeSession(factory: factory, guest: Scripted([tool, tool, tool, nil], then: tool))
        let seen = Task { () -> [DisplayProbe.Guest] in
            var found: [DisplayProbe.Guest] = []
            for await guest in await session.guests {
                found.append(guest)
                if found.count == 2 { break }
            }
            return found
        }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log("[server] INFO: New display: 1920x1080/160 (id=44)")
        #expect(await seen.value == [tool, tool])
        await session.stop()
    }

    static let blockedLine = "java.lang.SecurityException: Injecting input events requires the caller (or the source of the instrumentation, if any) to have the INJECT_EVENTS permission."

    @Test func inputBlockedIsReportedOncePerSession() async throws {
        let factory = SessionFactory()
        let session = makeSession(target: .mainScreen, factory: factory)
        let count = Counter()
        let watcher = Task { for await _ in await session.inputBlocked { count.increment() } }
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log(Self.blockedLine)
        await factory.made[0].log(Self.blockedLine)
        try await waitFor { count.value >= 1 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(count.value == 1)
        await session.stop()
        watcher.cancel()
    }

    @Test func displayIdStillFoundWhenBlockedLineComesFirst() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory, activity: Scripted([false, false], then: true))
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log(Self.blockedLine)
        await factory.made[0].log("[server] INFO: New display: 1920x1080/160 (id=44)")
        try await waitFor { await factory.made[0].sent.contains(.startApp("com.x")) }
        await session.stop()
    }

    @Test func startFailureIsAPhase() async throws {
        let factory = SessionFactory(failsToStart: true)
        let session = makeSession(factory: factory)
        let phases = Task { () -> [ReconnectingSession.Phase] in
            var seen: [ReconnectingSession.Phase] = []
            for await p in await session.phases {
                seen.append(p)
                if seen.count == 3 { break }
            }
            return seen
        }
        try await session.start()
        #expect(await phases.value == [.connecting, .failedToStart, .connecting])
        await session.stop()
    }

    @Test func noWatchdogForMainScreen() async throws {
        let factory = SessionFactory()
        let probed = SentSizes()
        let session = makeSession(target: .mainScreen, factory: factory, probed: probed)
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await factory.made[0].log("[server] INFO: New display: 1920x1080/160 (id=44)")
        try await Task.sleep(for: .milliseconds(150))
        #expect(probed.values.isEmpty)
        await session.stop()
    }

    @Test func lastResizeIsReplayedAfterReconnect() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory)
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await session.send(.resizeDisplay(width: 2400, height: 1200))
        await factory.made[0].end()
        try await waitFor { factory.made.count == 2 }
        // scrcpy 5.0.1 crashes (NPE in NewDisplayCapture.requestResize) if a resize arrives before capture starts.
        try await Task.sleep(for: .milliseconds(100))
        #expect(await factory.made[1].sent.isEmpty)
        await factory.made[1].emit(.session(width: 1920, height: 1080, clientResized: false))
        try await waitFor { await factory.made[1].sent.contains(.resizeDisplay(width: 2400, height: 1200)) }
        await session.stop()
    }

    @Test func resizeBeforeTheFirstPacketWaitsForIt() async throws {
        let factory = SessionFactory()
        let session = makeSession(factory: factory)
        try await session.start()
        try await waitFor { factory.made.count == 1 }
        await session.send(.resizeDisplay(width: 1600, height: 1400))
        try await Task.sleep(for: .milliseconds(100))
        #expect(await factory.made[0].sent.isEmpty)
        await factory.made[0].emit(.session(width: 1920, height: 1080, clientResized: false))
        try await waitFor { await factory.made[0].sent.contains(.resizeDisplay(width: 1600, height: 1400)) }
        await session.stop()
    }
}

final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = 0
    var value: Int { lock.withLock { _value } }
    func increment() { lock.withLock { _value += 1 } }
}
