import Foundation
import Testing
@testable import OmeCore

@Suite struct StreamSessionTests {
    @MainActor @Test func terminatorStopsAllRegisteredSessions() async {
        let terminator = SessionTerminator()
        let stopped = SentSizes()
        for i in 0..<3 {
            _ = terminator.register { stopped.append(UInt16(i), 0) }
        }
        await terminator.stopAll()
        #expect(stopped.values.count == 3)
    }

    @MainActor @Test func unregisteredSessionIsNotStopped() async {
        let terminator = SessionTerminator()
        let stopped = SentSizes()
        let id = terminator.register { stopped.append(1, 1) }
        terminator.unregister(id)
        await terminator.stopAll()
        #expect(stopped.values.isEmpty)
    }

    @MainActor @Test func terminatorGivesUpAfterTimeout() async {
        let terminator = SessionTerminator(timeout: .milliseconds(300))
        _ = terminator.register { try? await Task.sleep(for: .seconds(30)) }
        let start = ContinuousClock.now
        await terminator.stopAll()
        #expect(ContinuousClock.now - start < .seconds(10))
    }

    @MainActor @Test func quitWaitsForStopStartedByClosingWindow() async {
        let terminator = SessionTerminator()
        let stopped = SentSizes()
        let id = terminator.register {
            try? await Task.sleep(for: .milliseconds(200))
            stopped.append(1, 1)
        }
        terminator.stopNow(id)
        await terminator.stopAll()
        #expect(stopped.values.count == 1)
    }
}
