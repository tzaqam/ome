import Foundation

public struct AdbDevice: Equatable, Sendable {
    public let serial: String
    public let state: String
    public let model: String?
    public let isUSB: Bool

    public init(serial: String, state: String, model: String?, isUSB: Bool) {
        self.serial = serial
        self.state = state
        self.model = model
        self.isUSB = isUSB
    }
}

public enum AdbError: Error, Equatable {
    case notFound
    case failed(command: String, status: Int32, stderr: String)
}

public struct Adb: Sendable {
    public let executable: URL
    private let runner: ProcessRunner

    /// An installed adb comes first: two adb versions on one Mac kill each other's server on every call.
    public static func locate(
        fileExists: (String) -> Bool = FileManager.default.isExecutableFile(atPath:),
        home: String = NSHomeDirectory(),
        bundled: String? = Bundle.main.resourceURL?.appendingPathComponent("adb").path
    ) -> URL? {
        let candidates = [
            "/opt/homebrew/bin/adb",
            "/usr/local/bin/adb",
            "\(home)/Library/Android/sdk/platform-tools/adb",
            bundled,
            sharedPath(home: home),
        ]
        return candidates.compactMap { $0 }.first(where: fileExists).map(URL.init(fileURLWithPath:))
    }

    private static func sharedPath(home: String) -> String {
        "\(home)/Library/Application Support/\(Brand.name)/adb"
    }

    public static func shareBundled(home: String = NSHomeDirectory()) {
        guard let bundled = Bundle.main.resourceURL?.appendingPathComponent("adb"),
              FileManager.default.isExecutableFile(atPath: bundled.path) else { return }
        let shared = URL(fileURLWithPath: sharedPath(home: home))
        if FileManager.default.contentsEqual(atPath: bundled.path, andPath: shared.path) { return }
        try? FileManager.default.createDirectory(at: shared.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: shared)
        try? FileManager.default.copyItem(at: bundled, to: shared)
    }

    public init(executable: URL, runner: ProcessRunner) {
        self.executable = executable
        self.runner = runner
    }

    public func devices() async throws -> [AdbDevice] {
        let out = try await checked(["devices", "-l"])
        return out.stdout.split(separator: "\n").dropFirst().compactMap { line in
            let fields = line.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard fields.count >= 2 else { return nil }
            let attrs = fields.dropFirst(2)
            let model = attrs.first { $0.hasPrefix("model:") }.map { String($0.dropFirst("model:".count)) }
            let isUSB = attrs.contains { $0.hasPrefix("usb:") }
            return AdbDevice(serial: fields[0], state: fields[1], model: model, isUSB: isUSB)
        }
    }

    public func push(serial: String, local: URL, remote: String) async throws {
        _ = try await checked(["-s", serial, "push", local.path, remote])
    }

    public func forward(serial: String, localPort: UInt16, socketName: String) async throws {
        _ = try await checked(["-s", serial, "forward", "tcp:\(localPort)", "localabstract:\(socketName)"])
    }

    public func removeForward(serial: String, localPort: UInt16) async throws {
        _ = try await checked(["-s", serial, "forward", "--remove", "tcp:\(localPort)"])
    }

    public func pull(serial: String, remote: String, local: URL) async throws {
        _ = try await checked(["-s", serial, "pull", remote, local.path])
    }

    public func install(serial: String, apk: URL) async throws {
        _ = try await checked(["-s", serial, "install", "-r", apk.path])
    }

    public func removeReverse(serial: String, devicePort: UInt16) async throws {
        _ = try await checked(["-s", serial, "reverse", "--remove", "tcp:\(devicePort)"])
    }

    public func uninstall(serial: String, package: String) async throws {
        _ = try await checked(["-s", serial, "uninstall", package])
    }

    public func shellResult(serial: String, _ command: [String]) async throws -> ProcessResult {
        try await runner.run(executable, ["-s", serial, "shell"] + command)
    }

    /// True when adb cannot tell, so a flaky read never hides an app that is there.
    public func hasApp(_ package: String, serial: String) async -> Bool {
        guard let result = try? await shellResult(serial: serial, ["pm", "path", package]) else { return true }
        return result.stdout.contains("package:")
    }

    public func reverse(serial: String, devicePort: UInt16, localPort: UInt16) async throws {
        _ = try await checked(["-s", serial, "reverse", "tcp:\(devicePort)", "tcp:\(localPort)"])
    }

    public func shell(serial: String, _ command: [String]) async throws -> ProcessResult {
        try await checked(["-s", serial, "shell"] + command)
    }

    /// The command's stdout byte for byte; `shell` allocates a terminal, which is slower and not binary-safe.
    public func execOut(serial: String, _ command: String) async throws -> Data {
        try await runner.runData(executable, ["-s", serial, "exec-out", command])
    }

    public func spawnShell(serial: String, _ command: [String]) throws -> RunningProcess {
        try runner.spawn(executable, ["-s", serial, "shell"] + command)
    }

    private func checked(_ args: [String]) async throws -> ProcessResult {
        let result = try await runner.run(executable, args)
        guard result.status == 0 else {
            let command = args.first == "-s" ? args[2] : args[0]
            throw AdbError.failed(command: command, status: result.status, stderr: result.stderr)
        }
        return result
    }
}
