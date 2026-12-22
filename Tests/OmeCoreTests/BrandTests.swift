import AppKit
import Testing
@testable import OmeCore

@Test func brandNameIsSingleSource() {
    #expect(Brand.name == "Ome")
}

@Test func scrcpyServerIsBundled() throws {
    let url = try #require(OmeCore.resourceBundle.url(forResource: "scrcpy-server", withExtension: nil))
    #expect(try Data(contentsOf: url).count > 100_000)
}

@MainActor @Test func menuBarMarkIsATemplateOfThePhoneAndTheWindow() throws {
    let image = BrandMark.image()
    #expect(image.isTemplate)
    #expect(image.size == NSSize(width: 18, height: 18))
    let tiff = try #require(image.tiffRepresentation)
    let rep = try #require(NSBitmapImageRep(data: tiff))
    func alpha(_ x: CGFloat, _ y: CGFloat) -> CGFloat {
        rep.colorAt(x: Int(x * CGFloat(rep.pixelsWide)), y: Int(y * CGFloat(rep.pixelsHigh)))?.alphaComponent ?? 0
    }
    // Fractions from the top-left: the phone stands on the left, the window lies along the bottom.
    #expect(alpha(0.3, 0.3) > 0.9)
    #expect(alpha(0.75, 0.75) > 0.9)
    #expect(alpha(0.85, 0.15) < 0.1)
}
