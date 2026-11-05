import Foundation

/// One file per live `adb forward`, so tunnels left by a shim that died (kill -9, crash) can be removed later.
public struct ForwardRegistry: Sendable {
    private struct Entry: Codable {
        let serial: String
        let port: UInt16
        let pid: Int32
    }

    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var standard: ForwardRegistry {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return ForwardRegistry(directory: support.appendingPathComponent("\(Brand.name)/forwards"))
    }

    public func record(serial: String, port: UInt16, pid: Int32) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Entry(serial: serial, port: port, pid: pid))
        try data.write(to: file(for: port), options: .atomic)
    }

    public func remove(port: UInt16) {
        try? FileManager.default.removeItem(at: file(for: port))
    }

    public func takeStale(isRunning: (Int32) -> Bool) -> [(serial: String, port: UInt16)] {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.sorted { $0.path < $1.path }.compactMap { url in
            guard let data = try? Data(contentsOf: url),
                  let entry = try? JSONDecoder().decode(Entry.self, from: data),
                  !isRunning(entry.pid) else { return nil }
            try? FileManager.default.removeItem(at: url)
            return (entry.serial, entry.port)
        }
    }

    private func file(for port: UInt16) -> URL {
        directory.appendingPathComponent("\(port).json")
    }
}
