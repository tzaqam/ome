import Foundation

public enum AppActionError: Error, Equatable, LocalizedError {
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case let .failed(message): message
        }
    }
}

public enum AppAction: CaseIterable, Sendable {
    case forceStop, restart, clearData, uninstall

    public var title: String {
        switch self {
        case .forceStop: tr("Forzar cierre", "Force Stop")
        case .restart: tr("Reiniciar", "Restart")
        case .clearData: tr("Borrar datos…", "Clear Data…")
        case .uninstall: tr("Desinstalar…", "Uninstall…")
        }
    }

    public func confirmation(appName: String) -> (message: String, button: String)? {
        switch self {
        case .clearData: (tr("¿Borrar los datos de \(appName)?", "Clear the data of \(appName)?"), tr("Borrar", "Clear"))
        case .uninstall: (tr("¿Desinstalar \(appName)?", "Uninstall \(appName)?"), tr("Desinstalar", "Uninstall"))
        case .forceStop, .restart: nil
        }
    }

    public var relaunches: Bool { self == .restart || self == .clearData }
    public var closesWindow: Bool { self == .forceStop || self == .uninstall }

    /// System apps cannot be removed without root; `--user 0` removes them for the phone's user, like Settings does.
    public func shellCommand(package: String, isSystem: Bool) -> [String] {
        switch self {
        case .forceStop, .restart: ["am", "force-stop", package]
        case .clearData: ["pm", "clear", package]
        case .uninstall: isSystem ? ["pm", "uninstall", "--user", "0", package] : ["pm", "uninstall", package]
        }
    }

    /// `pm` can exit 0 while printing `Failure [...]`, so its output decides.
    public static func succeeded(_ action: AppAction, stdout: String) -> Bool {
        switch action {
        case .forceStop, .restart: true
        case .clearData, .uninstall: stdout.contains("Success")
        }
    }

    public static func isSystemApp(_ package: String, adb: Adb, serial: String) async -> Bool {
        guard let out = try? await adb.shell(serial: serial, ["pm", "list", "packages", "-s", package]) else { return false }
        return lists(package, in: out.stdout)
    }

    /// `pm list packages <filter>` matches substrings, so only an exact `package:<name>` line counts.
    static func lists(_ package: String, in output: String) -> Bool {
        output.split(whereSeparator: \.isNewline).contains { $0.trimmingCharacters(in: .whitespaces) == "package:\(package)" }
    }

    public func perform(package: String, isSystem: Bool, adb: Adb, serial: String) async throws {
        let result = try await adb.shellResult(serial: serial, shellCommand(package: package, isSystem: isSystem))
        guard result.status == 0, Self.succeeded(self, stdout: result.stdout) else {
            let line = result.stdout.split(separator: "\n").first { $0.hasPrefix("Fail") }.map(String.init)
            let fallback = [result.stdout, result.stderr].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .first { !$0.isEmpty } ?? "adb \(result.status)"
            throw AppActionError.failed(line ?? fallback)
        }
    }
}
