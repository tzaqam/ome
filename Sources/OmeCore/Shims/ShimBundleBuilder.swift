import CryptoKit
import Foundation

public struct ShimSpec: Equatable, Sendable {
    public let displayName: String
    public let bundleIdentifier: String
    public let target: SessionTarget
    public let isFiles: Bool

    public init(displayName: String, bundleIdentifier: String, target: SessionTarget, isFiles: Bool = false) {
        self.displayName = displayName
        self.bundleIdentifier = bundleIdentifier
        self.target = target
        self.isFiles = isFiles
    }

    public static func app(_ app: AndroidApp) -> ShimSpec {
        ShimSpec(displayName: app.name, bundleIdentifier: "dev.ome.app.\(app.package)", target: .app(app.package))
    }

    public static var phoneScreen: ShimSpec {
        ShimSpec(displayName: tr("Teléfono", "Phone"), bundleIdentifier: "dev.ome.phone", target: .mainScreen)
    }

    public static var files: ShimSpec {
        ShimSpec(displayName: tr("Archivos", "Files"), bundleIdentifier: "dev.ome.files", target: .mainScreen, isFiles: true)
    }

    /// Phone and Files have no Android icon of their own.
    var symbol: String? {
        if isFiles { return "folder.fill" }
        return target == .mainScreen ? "smartphone" : nil
    }

    public var targetValue: String {
        if isFiles { return "files" }
        return switch target {
        case let .app(package): package
        case .mainScreen: "phone"
        case .service: "service"
        }
    }
}

public struct ShimBundleBuilder: Sendable {
    public static let executableName = "OmeShim"

    private let shimExecutable: URL
    private let serverJar: URL
    private let directory: URL
    private let runner: ProcessRunner
    private let icons: IconStore?

    public init(shimExecutable: URL, serverJar: URL, directory: URL, runner: ProcessRunner, icons: IconStore? = nil) {
        self.shimExecutable = shimExecutable
        self.serverJar = serverJar
        self.directory = directory
        self.runner = runner
        self.icons = icons
    }

    public func bundleURL(for spec: ShimSpec) -> URL {
        let base = spec.displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        let plain = directory.appendingPathComponent("\(base).app")
        if let owner = targetValue(of: plain), owner != spec.targetValue {
            return directory.appendingPathComponent("\(base) (\(spec.targetValue)).app")
        }
        return plain
    }

    public func needsBuild(_ spec: ShimSpec) -> Bool {
        let plist = bundleURL(for: spec).appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: plist),
              let stored = info["OmeShimHash"] as? String,
              let current = try? Self.sha256(of: shimExecutable) else { return true }
        return stored != current || info["OmeIconHash"] as? String != iconHash(for: spec)
            || info["OmeShape"] as? String != shape(for: spec)?.rawValue
    }

    public func build(_ spec: ShimSpec) async throws -> URL {
        let bundle = bundleURL(for: spec)
        let fm = FileManager.default
        let staging = directory.appendingPathComponent(".staging-\(UUID().uuidString).app")
        let contents = staging.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        try fm.createDirectory(at: macOS, withIntermediateDirectories: true)
        try fm.createDirectory(at: resources, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        try fm.copyItem(at: shimExecutable, to: macOS.appendingPathComponent(Self.executableName))
        try fm.copyItem(at: serverJar, to: resources.appendingPathComponent("scrcpy-server"))
        let icns: Data
        if let symbol = spec.symbol {
            icns = try await LetterIcon.symbolIcns(symbol, runner: runner)
        } else if let png = realIconPNG(for: spec),
           let real = try? await LetterIcon.icns(fromPNG: png, fullBleed: isFullBleed(spec), runner: runner) {
            icns = real
        } else {
            icns = try await LetterIcon.icns(for: spec.displayName, runner: runner)
        }
        try icns.write(to: resources.appendingPathComponent("AppIcon.icns"))

        var info: [String: Any] = [
            "CFBundleIdentifier": spec.bundleIdentifier,
            "CFBundleDevelopmentRegion": "en",
            "CFBundleLocalizations": ["en", "es"],
            "CFBundleName": spec.displayName,
            "CFBundleDisplayName": spec.displayName,
            "CFBundleExecutable": Self.executableName,
            "CFBundlePackageType": "APPL",
            "CFBundleIconFile": "AppIcon",
            "CFBundleShortVersionString": "1.0",
            "LSMinimumSystemVersion": "14.0",
            "NSHighResolutionCapable": true,
            "OmeTarget": spec.targetValue,
            "OmeShimHash": try Self.sha256(of: shimExecutable),
            "OmeIconHash": iconHash(for: spec),
        ]
        info["OmeShape"] = shape(for: spec)?.rawValue
        let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
        try plist.write(to: contents.appendingPathComponent("Info.plist"))

        let sign = try await runner.run(URL(fileURLWithPath: "/usr/bin/codesign"), ["--force", "--sign", "-", staging.path])
        guard sign.status == 0 else {
            throw AdbError.failed(command: "codesign", status: sign.status, stderr: sign.stderr)
        }

        if fm.fileExists(atPath: bundle.path) {
            _ = try fm.replaceItemAt(bundle, withItemAt: staging)
        } else {
            try fm.moveItem(at: staging, to: bundle)
        }
        // Launch Services caches icons by modification date; touching the bundle makes it re-read them.
        try fm.setAttributes([.modificationDate: Date()], ofItemAtPath: bundle.path)
        return bundle
    }

    public func remove(_ spec: ShimSpec) throws {
        let bundle = bundleURL(for: spec)
        guard FileManager.default.fileExists(atPath: bundle.path) else { return }
        try FileManager.default.removeItem(at: bundle)
    }

    public func refreshInstalled() async throws -> [URL] {
        let bundles = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var rebuilt: [URL] = []
        for bundle in bundles where bundle.pathExtension == "app" && !bundle.lastPathComponent.hasPrefix(".") {
            guard let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")),
                  let name = info["CFBundleDisplayName"] as? String,
                  let identifier = info["CFBundleIdentifier"] as? String,
                  let target = info["OmeTarget"] as? String else { continue }
            let named: ShimSpec? = target == ShimSpec.files.targetValue ? .files : target == "phone" ? .phoneScreen : nil
            let spec = named ?? ShimSpec(displayName: name, bundleIdentifier: identifier, target: .app(target))
            // Phone and Files carry the Mac's language in their names, so a new language leaves the old copy behind.
            if named != nil, bundleURL(for: spec).lastPathComponent != bundle.lastPathComponent {
                try FileManager.default.removeItem(at: bundle)
            }
            if needsBuild(spec) {
                rebuilt.append(try await build(spec))
            }
        }
        return rebuilt
    }

    private func realIconPNG(for spec: ShimSpec) -> Data? {
        guard case let .app(package) = spec.target, let url = icons?.iconURL(for: package) else { return nil }
        return try? Data(contentsOf: url)
    }

    private func shape(for spec: ShimSpec) -> AppShape? {
        guard case let .app(package) = spec.target else { return nil }
        return icons?.shape(for: package)
    }

    private func isFullBleed(_ spec: ShimSpec) -> Bool {
        guard case let .app(package) = spec.target else { return false }
        return icons?.isFullBleed(package) ?? false
    }

    private func iconHash(for spec: ShimSpec) -> String {
        if spec.symbol != nil { return "symbol-v\(LetterIcon.styleVersion)" }
        guard let png = realIconPNG(for: spec) else { return "letter-v\(LetterIcon.styleVersion)" }
        let digest = SHA256.hash(data: png + Data([isFullBleed(spec) ? 1 : 0, UInt8(LetterIcon.styleVersion)]))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func targetValue(of bundle: URL) -> String? {
        NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist"))?["OmeTarget"] as? String
    }

    static func sha256(of file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
    }
}
