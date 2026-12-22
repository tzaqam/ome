import Foundation
import Testing
@testable import OmeCore

@Suite struct ForwardRegistryTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("forwards-\(UUID().uuidString)")

    @Test func recordAndRemove() throws {
        let registry = ForwardRegistry(directory: dir)
        try registry.record(serial: "R58", port: 4000, pid: 111)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("4000.json").path))
        registry.remove(port: 4000)
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("4000.json").path))
    }

    @Test func takeStaleReturnsOnlyDeadPids() throws {
        let registry = ForwardRegistry(directory: dir)
        try registry.record(serial: "R58", port: 4001, pid: 111)
        try registry.record(serial: "R58", port: 4002, pid: 222)
        let stale = registry.takeStale(isRunning: { $0 == 111 })
        #expect(stale.map(\.port) == [4002])
        #expect(stale.map(\.serial) == ["R58"])
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("4001.json").path))
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("4002.json").path))
    }

    @Test(.timeLimit(.minutes(1))) func sessionRecordsAndClearsForward() async throws {
        let registry = ForwardRegistry(directory: dir)
        let phone = try FakePhone(handshake: StreamDemuxerTests.handshake)
        let port = await phone.start()
        defer { phone.stop() }
        let options = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .app("x"))
        let session = ScrcpySession(adb: Adb(executable: URL(fileURLWithPath: "/opt/homebrew/bin/adb"), runner: FakeRunner()),
                                    serial: "RZ8T00TEST1", options: options, serverJar: URL(fileURLWithPath: "/tmp/j"),
                                    portAllocator: { port }, forwardRegistry: registry)
        try await session.start()
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(port).json").path))
        await session.stop()
        #expect(!FileManager.default.fileExists(atPath: dir.appendingPathComponent("\(port).json").path))
    }
}
