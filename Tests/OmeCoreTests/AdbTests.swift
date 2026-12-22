import Foundation
import Testing
@testable import OmeCore

final class FakeProcess: RunningProcess, @unchecked Sendable {
    let stdoutLines: AsyncStream<String>
    private let continuation: AsyncStream<String>.Continuation
    private let exit = AsyncStream<Int32>.makeStream()
    private let lock = NSLock()
    private var _terminated = false
    var terminated: Bool { lock.withLock { _terminated } }

    init() {
        (stdoutLines, continuation) = AsyncStream<String>.makeStream()
    }

    func terminate() {
        lock.withLock { _terminated = true }
        finish(status: 15)
    }

    func finish(status: Int32) {
        continuation.finish()
        exit.continuation.yield(status)
        exit.continuation.finish()
    }

    func waitUntilExit() async -> Int32 {
        for await s in exit.stream { return s }
        return 15
    }
}

final class FakeRunner: ProcessRunner, @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    var calls: [[String]] { lock.withLock { _calls } }
    var results: [String: ProcessResult] = [:]
    let process = FakeProcess()
    var blockOn: String?
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var released = false
    private let reachedGate = AsyncStream<Void>.makeStream()

    func releaseBlocked() {
        let toResume: [CheckedContinuation<Void, Never>] = lock.withLock {
            released = true
            defer { waiters.removeAll() }
            return waiters
        }
        toResume.forEach { $0.resume() }
    }

    func waitUntilBlocked() async {
        for await _ in reachedGate.stream { return }
    }

    func run(_ executable: URL, _ args: [String]) async throws -> ProcessResult {
        lock.withLock { _calls.append(args) }
        if let blockOn, args.contains(blockOn) {
            reachedGate.continuation.yield()
            // A continuation, not an AsyncStream: the caller may be a cancelled task and must still block.
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                let resumeNow: Bool = lock.withLock {
                    if released { return true }
                    waiters.append(c)
                    return false
                }
                if resumeNow { c.resume() }
            }
        }
        let key = args.dropFirst(args.first == "-s" ? 2 : 0).first ?? ""
        return results[key] ?? ProcessResult(status: 0, stdout: "", stderr: "")
    }

    func spawn(_ executable: URL, _ args: [String]) throws -> RunningProcess {
        lock.withLock { _calls.append(args) }
        return process
    }
}

@Suite(.timeLimit(.minutes(1))) struct SystemProcessRunnerTests {
    @Test func largeOutputDoesNotDeadlock() async throws {
        let result = try await SystemProcessRunner().run(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "head -c 300000 /dev/zero | tr '\\0' a"])
        #expect(result.status == 0)
        #expect(result.stdout.utf8.count == 300_000)
    }
}

@Suite(.timeLimit(.minutes(1))) struct InheritedPipeTests {
    /// `adb` forks its server daemon on first use, and the daemon can keep our stdout pipe open after the
    /// client exits; run() must still return with what the client printed.
    @Test func returnsWhenAGrandchildKeepsThePipeOpen() async throws {
        let start = ContinuousClock.now
        let result = try await SystemProcessRunner().run(
            URL(fileURLWithPath: "/bin/sh"), ["-c", "echo hola; sleep 20 &"])
        #expect(result.stdout == "hola\n")
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func spawnedProcessLinesIncludeStderr() async throws {
        let process = try SystemProcessRunner().spawn(URL(fileURLWithPath: "/bin/sh"), ["-c", "echo info; echo error >&2"])
        var lines: [String] = []
        for await line in process.stdoutLines { lines.append(line) }
        #expect(Set(lines) == ["info", "error"])
    }
}

@Suite struct AdbTests {
    let exe = URL(fileURLWithPath: "/opt/homebrew/bin/adb")

    @Test func parsesRealDevicesListOutput() async throws {
        let runner = FakeRunner()
        runner.results["devices"] = ProcessResult(status: 0, stdout: """
        List of devices attached
        RZ8T00TEST1            device usb:1118208X product:beyond2ltexx model:SM_G975F device:beyond2 transport_id:4
        192.0.2.15:34323   device product:beyond2ltexx model:SM_G975F device:beyond2 transport_id:3

        """, stderr: "")
        let devices = try await Adb(executable: exe, runner: runner).devices()
        #expect(devices == [
            AdbDevice(serial: "RZ8T00TEST1", state: "device", model: "SM_G975F", isUSB: true),
            AdbDevice(serial: "192.0.2.15:34323", state: "device", model: "SM_G975F", isUSB: false),
        ])
        #expect(runner.calls == [["devices", "-l"]])
    }

    @Test func knowsWhetherAnAppIsInstalled() async throws {
        let runner = FakeRunner()
        runner.results["shell"] = ProcessResult(status: 0, stdout: "package:/data/app/~~x==/com.x-1/base.apk\n", stderr: "")
        #expect(await Adb(executable: exe, runner: runner).hasApp("com.x", serial: "S1"))
        #expect(runner.calls == [["-s", "S1", "shell", "pm", "path", "com.x"]])
        runner.results["shell"] = ProcessResult(status: 1, stdout: "", stderr: "")
        #expect(!(await Adb(executable: exe, runner: runner).hasApp("com.x", serial: "S1")))
    }

    @Test func parsesUnauthorized() async throws {
        let runner = FakeRunner()
        runner.results["devices"] = ProcessResult(status: 0, stdout: """
        List of devices attached
        RZ8T00TEST1            unauthorized usb:1245184X transport_id:1
        """, stderr: "")
        let devices = try await Adb(executable: exe, runner: runner).devices()
        #expect(devices == [AdbDevice(serial: "RZ8T00TEST1", state: "unauthorized", model: nil, isUSB: true)])
    }

    @Test func locatePrefersHomebrew() {
        let url = Adb.locate(fileExists: { _ in true }, home: "/Users/x")
        #expect(url?.path == "/opt/homebrew/bin/adb")
    }

    @Test func locateFallsBackToSdk() {
        let sdk = "/Users/x/Library/Android/sdk/platform-tools/adb"
        let url = Adb.locate(fileExists: { $0 == sdk }, home: "/Users/x")
        #expect(url?.path == sdk)
    }

    @Test func locateReturnsNilWhenMissing() {
        #expect(Adb.locate(fileExists: { _ in false }, home: "/Users/x", bundled: nil) == nil)
    }

    @Test func bundledAdbIsOnlyTheFallback() {
        #expect(Adb.locate(fileExists: { _ in true }, home: "/Users/x", bundled: "/App/Contents/Resources/adb")?.path
            == "/opt/homebrew/bin/adb")
        #expect(Adb.locate(fileExists: { $0.hasPrefix("/App") }, home: "/Users/x", bundled: "/App/Contents/Resources/adb")?.path
            == "/App/Contents/Resources/adb")
    }

    @Test func sharedCopyIsFoundWithoutABundle() {
        let shared = "/Users/x/Library/Application Support/Ome/adb"
        #expect(Adb.locate(fileExists: { $0 == shared }, home: "/Users/x", bundled: nil)?.path == shared)
    }

    @Test func forwardBuildsExpectedArgs() async throws {
        let runner = FakeRunner()
        try await Adb(executable: exe, runner: runner)
            .forward(serial: "RZ8T00TEST1", localPort: 27183, socketName: "scrcpy_0000abcd")
        #expect(runner.calls == [["-s", "RZ8T00TEST1", "forward", "tcp:27183", "localabstract:scrcpy_0000abcd"]])
    }

    @Test func nonZeroExitThrowsWithStderr() async {
        let runner = FakeRunner()
        runner.results["push"] = ProcessResult(status: 1, stdout: "", stderr: "no devices")
        await #expect(throws: AdbError.failed(command: "push", status: 1, stderr: "no devices")) {
            try await Adb(executable: exe, runner: runner)
                .push(serial: "X", local: URL(fileURLWithPath: "/tmp/a"), remote: "/data/local/tmp/a")
        }
    }
}
