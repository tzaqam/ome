import Foundation

public enum UploadPlanner {
    public static let destinationFolder = "/sdcard/Download"

    /// Names are composed (NFC): macOS hands out decomposed ones, which Android tools do not match.
    public static func destinationName(for rawName: String, existing: Set<String>) -> String {
        let name = rawName.precomposedStringWithCanonicalMapping
        // /sdcard is case-insensitive: "foto.jpg" and "Foto.JPG" are the same file there.
        let taken = Set(existing.map { $0.precomposedStringWithCanonicalMapping.lowercased() })
        guard taken.contains(name.lowercased()) else { return name }
        let ext = (name as NSString).pathExtension
        let stem = ext.isEmpty ? name : (name as NSString).deletingPathExtension
        var counter = 2
        while true {
            let candidate = ext.isEmpty ? "\(stem) (\(counter))" : "\(stem) (\(counter)).\(ext)"
            if !taken.contains(candidate.lowercased()) { return candidate }
            counter += 1
        }
    }

    public static func isAPK(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "apk"
    }
}
