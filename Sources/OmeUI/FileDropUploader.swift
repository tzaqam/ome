import Foundation
import OmeCore

public struct FileDropUploader: Sendable {
    private let adb: Adb
    private let scan: @Sendable (String) async -> Void

    public init(adb: Adb, scan: @escaping @Sendable (String) async -> Void) {
        self.adb = adb
        self.scan = scan
    }

    public func upload(_ urls: [URL]) async {
        guard let serial = await AppSupport.firstUSBSerial(adb) else { return }
        let listing = try? await adb.shell(serial: serial, ["ls", "-1", UploadPlanner.destinationFolder])
        var existing = Set((listing?.stdout ?? "").split(separator: "\n").map(String.init))
        for url in urls {
            if UploadPlanner.isAPK(url) {
                try? await adb.install(serial: serial, apk: url)
                continue
            }
            let name = UploadPlanner.destinationName(for: url.lastPathComponent, existing: existing)
            existing.insert(name)
            let remote = "\(UploadPlanner.destinationFolder)/\(name)"
            // Pushed under an ASCII name and renamed on the phone: see ShellPath for why.
            let temporary = "\(UploadPlanner.destinationFolder)/.ome-upload-\(UUID().uuidString)"
            do {
                try await adb.push(serial: serial, local: url, remote: temporary)
                _ = try await adb.shell(serial: serial, [ShellPath.renameCommand(from: temporary, to: remote)])
                await scan(remote)
            } catch {
                _ = try? await adb.shell(serial: serial, ["rm", "-f", temporary])
                continue
            }
        }
    }
}
