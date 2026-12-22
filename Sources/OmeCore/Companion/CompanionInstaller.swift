import Foundation

public struct CompanionInstaller: Sendable {
    public static let package = "dev.ome.companion"
    public static let listener = "dev.ome.companion/dev.ome.companion.OmeNotificationListener"
    public static let port: UInt16 = 27199

    private let adb: Adb
    private let apk: URL
    private let bundledVersion: Int

    public init(adb: Adb, apk: URL, bundledVersion: Int) {
        self.adb = adb
        self.apk = apk
        self.bundledVersion = bundledVersion
    }

    public enum Outcome: Equatable, Sendable {
        case ready
        case failed(reason: String, code: String?)
    }

    /// `willInstall` runs only when the companion is missing or older, right before installing it.
    public func ensure(serial: String, willInstall: @Sendable () async -> Void = {}) async -> Outcome {
        let installed: Int?
        do {
            let dumpsys = try await adb.shell(serial: serial, ["dumpsys", "package", Self.package])
            installed = Self.installedVersion(fromDumpsys: dumpsys.stdout)
        } catch {
            return .failed(reason: Self.linkFailure, code: nil)
        }
        if installed.map({ $0 < bundledVersion }) ?? true {
            await willInstall()
            do {
                try await install(serial: serial)
            } catch where installed != nil {
                // An upgrade can fail (signature mismatch, OEM install block); the older companion still works.
            } catch {
                return .failed(reason: Self.installFailure(of: error), code: Self.failureCode(of: error))
            }
        }
        do {
            _ = try await adb.shell(serial: serial, ["cmd", "notification", "allow_listener", Self.listener])
            try await adb.reverse(serial: serial, devicePort: Self.port, localPort: Self.port)
            return .ready
        } catch {
            return .failed(reason: Self.linkFailure, code: nil)
        }
    }

    private static var linkFailure: String { tr("No se pudo conectar con la app de apoyo", "Couldn't connect to the companion app") }

    private func install(serial: String) async throws {
        do {
            try await adb.install(serial: serial, apk: apk)
        } catch let AdbError.failed(_, _, stderr) where stderr.contains("INSTALL_FAILED_UPDATE_INCOMPATIBLE") {
            // Built on another machine with another debug key; Android only accepts it after removing the old one.
            try await adb.uninstall(serial: serial, package: Self.package)
            try await adb.install(serial: serial, apk: apk)
        }
    }

    private static func installFailure(of error: Error) -> String {
        // Android refuses a full disk with an exception before the install starts, so it carries no INSTALL_FAILED code.
        if case let AdbError.failed(_, _, stderr) = error,
           stderr.contains("INSTALL_FAILED_INSUFFICIENT_STORAGE") || stderr.contains("not enough space") {
            return tr("El teléfono no tiene espacio", "The phone is out of space")
        }
        return tr("No se pudo instalar la app de apoyo", "Couldn't install the companion app")
    }

    private static func failureCode(of error: Error) -> String? {
        guard case let AdbError.failed(_, _, stderr) = error else { return nil }
        return failureCode(fromStderr: stderr)
    }

    static func failureCode(fromStderr stderr: String) -> String? {
        guard let range = stderr.range(of: #"INSTALL_(PARSE_)?FAILED_[A-Z_]+"#, options: .regularExpression) else { return nil }
        return String(stderr[range])
    }

    static func installedVersion(fromDumpsys output: String) -> Int? {
        guard let range = output.range(of: "versionCode=") else { return nil }
        return Int(output[range.upperBound...].prefix { $0.isNumber })
    }
}
