import AppKit
import Foundation
import Testing
@testable import OmeCore

func samplePNG(color: NSColor = .systemRed, size: Int = 192) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    color.setFill()
    NSRect(x: 0, y: 0, width: size, height: size).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

@Suite struct IconStoreTests {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("icons-\(UUID().uuidString)")

    @Test func savesOnlyAppsWithIcons() throws {
        let store = IconStore(directory: dir)
        try store.save([
            CompanionApp(package: "com.a", name: "A", isSystem: false, iconPNG: samplePNG()),
            CompanionApp(package: "com.b", name: "B", isSystem: false, iconPNG: nil),
        ])
        #expect(store.iconURL(for: "com.a") != nil)
        #expect(store.iconURL(for: "com.b") == nil)
    }

    @Test func iconURLNilWhenMissing() {
        #expect(IconStore(directory: dir).iconURL(for: "com.none") == nil)
    }

    @Test func remembersFullBleedIcons() throws {
        let store = IconStore(directory: dir)
        try store.save([CompanionApp(package: "com.a", name: "A", isSystem: false, iconPNG: samplePNG(), iconFullBleed: true)])
        #expect(store.isFullBleed("com.a"))
        try store.save([CompanionApp(package: "com.a", name: "A", isSystem: false, iconPNG: samplePNG(), iconFullBleed: false)])
        #expect(!store.isFullBleed("com.a"))
    }

    @Test func remembersEachAppsShapeEvenWithoutAnIcon() throws {
        let store = IconStore(directory: dir)
        try store.save([CompanionApp(package: "com.a", name: "A", isSystem: false, iconPNG: nil, orientation: 1)])
        #expect(store.shape(for: "com.a") == .portrait)
        try store.save([CompanionApp(package: "com.a", name: "A", isSystem: false, iconPNG: nil)])
        #expect(store.shape(for: "com.a") == nil)
    }

    @Test func fullBleedIconGetsMacShape() throws {
        let png = try LetterIcon.macShaped(samplePNG(), fullBleed: true, pixels: 256)
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(rep.colorAt(x: 4, y: 4)?.alphaComponent == 0)
        #expect(rep.colorAt(x: 128, y: 128)?.alphaComponent == 1)
        #expect(rep.colorAt(x: 128, y: 10)?.alphaComponent == 0)
    }

    @Test func iconsCarryPhoneBadge() throws {
        let png = try LetterIcon.macShaped(samplePNG(color: .white), fullBleed: true, pixels: 256)
        let rep = try #require(NSBitmapImageRep(data: png))
        let badge = try #require(rep.colorAt(x: 215, y: 185)?.usingColorSpace(.deviceRGB))
        #expect(badge.brightnessComponent < 0.3)
        let body = try #require(rep.colorAt(x: 90, y: 90)?.usingColorSpace(.deviceRGB))
        #expect(body.brightnessComponent > 0.9)
    }

    /// macOS 26 shrinks any icon whose silhouette is not the standard rounded square into a gray frame,
    /// so nothing (badge included) may be drawn outside it.
    @Test func nothingOutsideTheMacShape() throws {
        for png in [try LetterIcon.macShaped(samplePNG(color: .white), fullBleed: true, pixels: 256),
                    try LetterIcon.macShaped(samplePNG(color: .blue), fullBleed: false, pixels: 256),
                    try LetterIcon.png(for: "Chrome", pixels: 256)] {
            let rep = try #require(NSBitmapImageRep(data: png))
            for (x, y) in [(250, 128), (128, 250), (245, 245), (232, 232), (6, 250), (226, 226), (29, 29)] {
                #expect(rep.colorAt(x: x, y: y)?.alphaComponent == 0, "pixel \(x),\(y)")
            }
        }
    }

    @Test func followsAppleIconGrid() throws {
        let rep = try #require(NSBitmapImageRep(data: try LetterIcon.png(for: "Chrome", pixels: 1024)))
        #expect(rep.colorAt(x: 512, y: 99)?.alphaComponent == 0)
        #expect(rep.colorAt(x: 512, y: 101)?.alphaComponent == 1)
        #expect(rep.colorAt(x: 922, y: 512)?.alphaComponent == 1)
        #expect(rep.colorAt(x: 925, y: 512)?.alphaComponent == 0)
    }

    @Test func badgeCanBeLeftOut() throws {
        let png = try LetterIcon.macShaped(samplePNG(color: .white), fullBleed: true, pixels: 256, badge: false)
        let rep = try #require(NSBitmapImageRep(data: png))
        let corner = try #require(rep.colorAt(x: 215, y: 185)?.usingColorSpace(.deviceRGB))
        #expect(corner.brightnessComponent > 0.9)
    }
}
