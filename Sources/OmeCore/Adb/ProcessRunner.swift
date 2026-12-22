import Foundation

public struct ProcessResult: Sendable, Equatable {
    public let status: Int32
    public let stdout: String
    public let stderr: String

    public init(status: Int32, stdout: String, stderr: String) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
    }
}

public protocol RunningProcess: AnyObject, Sendable {
    var stdoutLines: AsyncStream<String> { get }
    func terminate()
    func waitUntilExit() async -> Int32
}

public protocol ProcessRunner: Sendable {
    func run(_ executable: URL, _ args: [String]) async throws -> ProcessResult
    func spawn(_ executable: URL, _ args: [String]) throws -> RunningProcess
    func runData(_ executable: URL, _ args: [String]) async throws -> Data
}

public extension ProcessRunner {
    func runData(_ executable: URL, _ args: [String]) async throws -> Data {
        Data(try await run(executable, args).stdout.utf8)
    }
}

public struct SystemProcessRunner: ProcessRunner {
    public init() {}

    public func run(_ executable: URL, _ args: [String]) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = args
        let out = Pipe()
        let err = Pipe()
        process.standardOutput = out
        process.standardError = err
        process.standardInput = FileHandle.nullDevice

        // Both pipes are drained while the process runs: a child blocks once a pipe buffer (64 KB) fills,
        // and `dumpsys` output is far larger than that.
        let stdout = PipeCollector(out.fileHandleForReading)
        let stderr = PipeCollector(err.fileHandleForReading)
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { p in
                continuation.resume(returning: ProcessResult(
                    status: p.terminationStatus,
                    stdout: String(decoding: stdout.finish(), as: UTF8.self),
                    stderr: String(decoding: stderr.finish(), as: UTF8.self)
                ))
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }

    public func spawn(_ executable: URL, _ args: [String]) throws -> RunningProcess {
        try SystemRunningProcess(executable: executable, args: args)
    }

    public func runData(_ executable: URL, _ args: [String]) async throws -> Data {
        let process = Process()
        process.executableURL = executable
        process.arguments = args
        let out = Pipe()
        process.standardOutput = out
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let stdout = PipeCollector(out.fileHandleForReading)
        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { _ in continuation.resume(returning: stdout.finish()) }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}

final class SystemRunningProcess: RunningProcess, @unchecked Sendable {
    let stdoutLines: AsyncStream<String>
    private let process = Process()
    private let exit = AsyncStream<Int32>.makeStream(bufferingPolicy: .bufferingNewest(1))

    /// stderr joins stdout: the scrcpy server writes its warnings and errors there.
    init(executable: URL, args: [String]) throws {
        let (lines, continuation) = AsyncStream<String>.makeStream()
        stdoutLines = lines
        process.executableURL = executable
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        let out = Pipe()
        process.standardOutput = out
        process.standardError = out

        let pending = LineBuffer()
        out.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                if let rest = pending.drainRemainder() { continuation.yield(rest) }
                continuation.finish()
                return
            }
            for line in pending.append(chunk) { continuation.yield(line) }
        }
        let exitContinuation = exit.continuation
        process.terminationHandler = { p in
            exitContinuation.yield(p.terminationStatus)
            exitContinuation.finish()
        }
        try process.run()
    }

    func terminate() {
        guard process.isRunning else { return }
        process.terminate()
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [process] in
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    func waitUntilExit() async -> Int32 {
        for await status in exit.stream { return status }
        return process.terminationStatus
    }
}

/// Only touched from one FileHandle readability handler, which Foundation calls serially.
private final class LineBuffer: @unchecked Sendable {
    private var data = Data()

    func append(_ chunk: Data) -> [String] {
        data.append(chunk)
        var lines: [String] = []
        while let nl = data.firstIndex(of: 0x0a) {
            lines.append(String(decoding: data[data.startIndex..<nl], as: UTF8.self))
            data.removeSubrange(data.startIndex...nl)
        }
        return lines
    }

    func drainRemainder() -> String? {
        defer { data.removeAll() }
        return data.isEmpty ? nil : String(decoding: data, as: UTF8.self)
    }
}

private final class PipeCollector: @unchecked Sendable {
    /// After the child exits, how long to wait for EOF. A grandchild that inherited the pipe (adb's
    /// forked server daemon) can keep it open indefinitely; the child's own output is already in by then.
    private static let eofGrace: DispatchTimeInterval = .milliseconds(500)

    private let handle: FileHandle
    private let lock = NSLock()
    private let eof = DispatchSemaphore(value: 0)
    private var data = Data()

    init(_ handle: FileHandle) {
        self.handle = handle
        handle.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard let self else { return }
            if chunk.isEmpty {
                h.readabilityHandler = nil
                self.eof.signal()
            } else {
                self.lock.withLock { self.data.append(chunk) }
            }
        }
    }

    func finish() -> Data {
        _ = eof.wait(timeout: .now() + Self.eofGrace)
        handle.readabilityHandler = nil
        return lock.withLock { data }
    }
}
