import Foundation

public struct AndroidApp: Equatable, Sendable, Codable {
    public let name: String
    public let package: String
    public let isSystem: Bool

    public init(name: String, package: String, isSystem: Bool) {
        self.name = name
        self.package = package
        self.isSystem = isSystem
    }
}

public enum AppList {
    public static let cacheURL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("\(Brand.name)/apps.json")

    public static func loadCached() -> [AndroidApp] {
        guard let data = try? Data(contentsOf: cacheURL) else { return [] }
        return (try? JSONDecoder().decode([AndroidApp].self, from: data)) ?? []
    }

    /// Parses scrcpy-server's `list_apps=true` output: ` * Name<pad>package` (system) or ` - Name<pad>package`.
    public static func parse(_ serverOutput: String) -> [AndroidApp] {
        serverOutput.split(separator: "\n").compactMap { raw in
            let line = raw.drop { $0 == " " }
            guard let marker = line.first, marker == "*" || marker == "-", line.dropFirst().first == " " else { return nil }
            let rest = line.dropFirst(2).trimmingCharacters(in: .whitespaces)
            guard let split = rest.lastIndex(of: " ") else { return nil }
            let name = rest[..<split].trimmingCharacters(in: .whitespaces)
            let package = String(rest[rest.index(after: split)...])
            guard !name.isEmpty, !package.isEmpty else { return nil }
            return AndroidApp(name: name, package: package, isSystem: marker == "*")
        }
    }

    public static func fetch(adb: Adb, serial: String, serverJar: URL) async throws -> [AndroidApp] {
        let jar = String(format: "/data/local/tmp/ome-list-%08x.jar", ServerOptions.randomScid())
        try await adb.push(serial: serial, local: serverJar, remote: jar)
        let result = try await adb.shell(serial: serial, [
            "CLASSPATH=\(jar)", "app_process", "/", "com.genymobile.scrcpy.Server", ServerOptions.serverVersion,
            "log_level=info", "list_apps=true",
        ])
        return parse(result.stdout)
    }
}
