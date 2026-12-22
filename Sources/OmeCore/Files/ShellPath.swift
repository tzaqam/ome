import Foundation

/// Foundation's Process passes arguments through fileSystemRepresentation, which on macOS decomposes
/// accents ("ñ" → "n" + U+0303), so a non-ASCII path given to adb arrives decomposed on the phone.
/// The fix is to keep the command ASCII: the device's printf rebuilds the exact UTF-8 bytes from octal escapes.
public enum ShellPath {
    public static func renameCommand(from source: String, to target: String) -> String {
        "mv -n \(quoted(source)) \"$(printf '\(printfFormat(target))')\""
    }

    public static func copyCommand(from source: String, to asciiTarget: String) -> String {
        "cp \"$(printf '\(printfFormat(source))')\" \(quoted(asciiTarget))"
    }

    public static func touchAndScanCommand(_ path: String) -> String {
        let quoted = "\"$(printf '\(printfFormat(path))')\""
        return "touch \(quoted) && am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d \"file://\"\(quoted) >/dev/null"
    }

    public static func printfFormat(_ text: String) -> String {
        var out = ""
        for byte in text.precomposedStringWithCanonicalMapping.utf8 {
            let scalar = Unicode.Scalar(byte)
            let safe = byte < 0x80 && (scalar.properties.isAlphabetic || "0123456789 ._-/()".unicodeScalars.contains(scalar))
            out += safe ? String(scalar) : String(format: "\\%03o", byte)
        }
        return out
    }

    private static func quoted(_ ascii: String) -> String {
        "'" + ascii.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
