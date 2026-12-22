import Foundation
import Testing
@testable import OmeCore

@Suite struct UploadPlannerTests {
    @Test func freeName() {
        #expect(UploadPlanner.destinationName(for: "foto.jpg", existing: ["otra.jpg"]) == "foto.jpg")
    }

    @Test func collisionAddsCounter() {
        #expect(UploadPlanner.destinationName(for: "foto.jpg", existing: ["foto.jpg"]) == "foto (2).jpg")
        #expect(UploadPlanner.destinationName(for: "foto.jpg", existing: ["foto.jpg", "foto (2).jpg"]) == "foto (3).jpg")
        #expect(UploadPlanner.destinationName(for: "LEEME", existing: ["LEEME"]) == "LEEME (2)")
    }

    @Test func keepsAccentsAndSpaces() {
        #expect(UploadPlanner.destinationName(for: "Año nuevo.pdf", existing: []) == "Año nuevo.pdf")
    }

    /// macOS file URLs hand out decomposed names (n + combining tilde); Android tools expect composed ones.
    @Test func normalizesToComposedForm() {
        let decomposed = "Ome prueba n\u{0303}.txt"
        let name = UploadPlanner.destinationName(for: decomposed, existing: [])
        #expect(name.unicodeScalars.count == "Ome prueba ñ.txt".unicodeScalars.count)
        #expect(UploadPlanner.destinationName(for: decomposed, existing: ["Ome prueba ñ.txt"]) == "Ome prueba ñ (2).txt")
    }

    @Test func apkDetection() {
        #expect(UploadPlanner.isAPK(URL(fileURLWithPath: "/tmp/app.APK")))
        #expect(!UploadPlanner.isAPK(URL(fileURLWithPath: "/tmp/app.apk.zip")))
    }
}

@Suite struct ShellPathTests {
    /// Decodes what `printf '<format>'` would print, for the escapes ShellPath emits.
    func printfDecode(_ format: String) -> [UInt8] {
        var out: [UInt8] = []
        var chars = Array(format.utf8)[...]
        while let c = chars.popFirst() {
            if c == UInt8(ascii: "\\") {
                let digits = chars.prefix(3)
                chars = chars.dropFirst(3)
                out.append(UInt8(String(decoding: digits, as: UTF8.self), radix: 8)!)
            } else {
                out.append(c)
            }
        }
        return out
    }

    @Test func renameCommandIsASCIIAndExact() {
        let target = "/sdcard/Download/Año nuevo 'ñ' 100%.pdf"
        let command = ShellPath.renameCommand(from: "/sdcard/Download/.ome-tmp", to: target)
        #expect(command.unicodeScalars.allSatisfy { $0.isASCII })
        let format = command.components(separatedBy: "printf '")[1].components(separatedBy: "'")[0]
        #expect(printfDecode(format) == Array(target.precomposedStringWithCanonicalMapping.utf8))
    }

    @Test func touchAndScanNamesTheSamePathTwice() {
        let target = "/sdcard/Download/Año nuevo.pdf"
        let command = ShellPath.touchAndScanCommand(target)
        #expect(command.unicodeScalars.allSatisfy { $0.isASCII })
        let formats = command.components(separatedBy: "printf '").dropFirst().map { $0.components(separatedBy: "'")[0] }
        #expect(formats.count == 2)
        #expect(formats.allSatisfy { printfDecode($0) == Array(target.utf8) })
        #expect(command.contains("MEDIA_SCANNER_SCAN_FILE -d \"file://\"\"$(printf"))
    }

    @Test func copyCommandRebuildsTheSourcePath() {
        let source = "/sdcard/DCIM/Camera/cumpleaños.jpg"
        let command = ShellPath.copyCommand(from: source, to: "/sdcard/.ome-pull")
        #expect(command.unicodeScalars.allSatisfy { $0.isASCII })
        #expect(command.hasPrefix("cp \"$(printf '"))
        #expect(command.hasSuffix(" '/sdcard/.ome-pull'"))
        let format = command.components(separatedBy: "printf '")[1].components(separatedBy: "'")[0]
        #expect(printfDecode(format) == Array(source.utf8))
    }
}
