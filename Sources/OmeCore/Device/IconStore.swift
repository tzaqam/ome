import Foundation

public struct IconStore: Sendable {
    private let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public static var standard: IconStore {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return IconStore(directory: support.appendingPathComponent("\(Brand.name)/icons"))
    }

    public func save(_ apps: [CompanionApp]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for app in apps {
            let shapeFile = shapeFile(for: app.package)
            if let orientation = app.orientation {
                try Data(AppShape(orientation: orientation).rawValue.utf8).write(to: shapeFile, options: .atomic)
            } else {
                try? FileManager.default.removeItem(at: shapeFile)
            }
            guard let png = app.iconPNG else { continue }
            let url = file(for: app.package)
            if (try? Data(contentsOf: url)) != png {
                try png.write(to: url, options: .atomic)
            }
            let marker = fullBleedMarker(for: app.package)
            if app.iconFullBleed == true {
                FileManager.default.createFile(atPath: marker.path, contents: Data())
            } else {
                try? FileManager.default.removeItem(at: marker)
            }
        }
    }

    public func iconURL(for package: String) -> URL? {
        let url = file(for: package)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func isFullBleed(_ package: String) -> Bool {
        FileManager.default.fileExists(atPath: fullBleedMarker(for: package).path)
    }

    public func shape(for package: String) -> AppShape? {
        (try? String(contentsOf: shapeFile(for: package), encoding: .utf8)).flatMap(AppShape.init(rawValue:))
    }

    private func shapeFile(for package: String) -> URL {
        directory.appendingPathComponent("\(package).shape")
    }

    private func fullBleedMarker(for package: String) -> URL {
        directory.appendingPathComponent("\(package).fullbleed")
    }

    private func file(for package: String) -> URL {
        directory.appendingPathComponent("\(package).png")
    }
}
