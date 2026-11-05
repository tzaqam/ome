import AppKit
import Foundation

public enum LetterIcon {
    private static let sizes: [(name: String, pixels: Int)] = [
        ("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64),
        ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512),
        ("512x512", 512), ("512x512@2x", 1024),
    ]

    public static func icns(for name: String, runner: ProcessRunner) async throws -> Data {
        try await icns(runner: runner) { pixels in try png(for: name, pixels: pixels) }
    }

    public static func symbolIcns(_ symbol: String, runner: ProcessRunner) async throws -> Data {
        try await icns(runner: runner) { pixels in try symbolPNG(symbol, pixels: pixels) }
    }

    static func symbolPNG(_ symbol: String, pixels: Int) throws -> Data {
        guard let rep = bitmap(pixels) else { throw CocoaError(.fileWriteUnknown) }
        let side = CGFloat(pixels)
        let rect = iconRect(canvas: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let gradient = NSGradient(starting: NSColor(calibratedRed: 0.33, green: 0.67, blue: 1, alpha: 1),
                                  ending: NSColor(calibratedRed: 0.05, green: 0.42, blue: 0.93, alpha: 1))
        gradient?.draw(in: iconShape(canvas: side), angle: -90)
        let configuration = NSImage.SymbolConfiguration(pointSize: rect.height * 0.42, weight: .medium)
            .applying(.init(paletteColors: [.white]))
        if let glyph = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(configuration) {
            let size = glyph.size
            glyph.draw(in: NSRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height))
        }
        drawBadge(canvas: side)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    public static func icns(fromPNG source: Data, fullBleed: Bool, runner: ProcessRunner) async throws -> Data {
        guard NSImage(data: source) != nil else { throw CocoaError(.fileReadCorruptFile) }
        return try await icns(runner: runner) { pixels in try macShaped(source, fullBleed: fullBleed, pixels: pixels) }
    }

    private static func icns(runner: ProcessRunner, png: (Int) throws -> Data) async throws -> Data {
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ome-icon-\(UUID().uuidString)")
        let iconset = work.appendingPathComponent("AppIcon.iconset")
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }

        for size in sizes {
            try png(size.pixels).write(to: iconset.appendingPathComponent("icon_\(size.name).png"))
        }
        let output = work.appendingPathComponent("AppIcon.icns")
        let result = try await runner.run(URL(fileURLWithPath: "/usr/bin/iconutil"),
                                          ["-c", "icns", iconset.path, "-o", output.path])
        guard result.status == 0 else {
            throw AdbError.failed(command: "iconutil", status: result.status, stderr: result.stderr)
        }
        return try Data(contentsOf: output)
    }

    public static func macShaped(_ source: Data, fullBleed: Bool, pixels: Int, badge: Bool = true) throws -> Data {
        guard let image = NSImage(data: source), let rep = bitmap(pixels) else { throw CocoaError(.fileWriteUnknown) }
        let side = CGFloat(pixels)
        let rect = iconRect(canvas: side)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        let shape = iconShape(canvas: side)
        shape.addClip()
        if fullBleed {
            image.draw(in: rect)
        } else {
            NSColor.white.setFill()
            shape.fill()
            image.draw(in: rect.insetBy(dx: rect.width * 0.1, dy: rect.height * 0.1))
        }
        NSGraphicsContext.restoreGraphicsState()
        if badge {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            drawBadge(canvas: side)
            NSGraphicsContext.restoreGraphicsState()
        }
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    /// Bumped whenever the drawing changes, so installed shims get rebuilt.
    static let styleVersion = 6

    /// Stays inside the rounded square: macOS 26 puts icons whose silhouette breaks that shape in a gray frame.
    private static func drawBadge(canvas side: CGFloat) {
        let shape = iconRect(canvas: side)
        let diameter = shape.width * 0.38
        let margin = shape.width * 0.03
        let badge = NSRect(x: shape.maxX - diameter - margin, y: shape.minY + margin, width: diameter, height: diameter)
        NSGraphicsContext.saveGraphicsState()
        iconShape(canvas: side).addClip()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = side * 0.015
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
        shadow.set()
        NSColor(white: 0.12, alpha: 1).setFill()
        NSBezierPath(ovalIn: badge).fill()
        NSGraphicsContext.restoreGraphicsState()
        let flipped = NSAffineTransform()
        flipped.translateX(by: 0, yBy: badge.midY * 2)
        flipped.scaleX(by: 1, yBy: -1)
        NSGraphicsContext.saveGraphicsState()
        flipped.concat()
        BrandMark.draw(in: badge.insetBy(dx: diameter * 0.2, dy: diameter * 0.2), color: .white,
                       gap: NSColor(white: 0.12, alpha: 1))
        NSGraphicsContext.restoreGraphicsState()
    }

    /// Apple's macOS icon grid, defined at 1024 px: an 824 px rounded square, 100 px margins, 185.4 px radius.
    private static func iconRect(canvas side: CGFloat) -> NSRect {
        let inset = side * 100 / 1024
        return NSRect(x: inset, y: inset, width: side * 824 / 1024, height: side * 824 / 1024)
    }

    private static func iconShape(canvas side: CGFloat) -> NSBezierPath {
        let radius = side * 185.4 / 1024
        return NSBezierPath(roundedRect: iconRect(canvas: side), xRadius: radius, yRadius: radius)
    }

    private static func bitmap(_ pixels: Int) -> NSBitmapImageRep? {
        NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
    }

    static func png(for name: String, pixels: Int) throws -> Data {
        guard let rep = bitmap(pixels) else { throw CocoaError(.fileWriteUnknown) }
        let side = CGFloat(pixels)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = iconRect(canvas: side)
        color(for: name).setFill()
        iconShape(canvas: side).fill()
        let letter = String(name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: rect.height * 0.55, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        let text = NSAttributedString(string: letter, attributes: attributes)
        let textSize = text.size()
        text.draw(at: NSPoint(x: rect.midX - textSize.width / 2, y: rect.midY - textSize.height / 2))
        drawBadge(canvas: side)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        return data
    }

    private static func color(for name: String) -> NSColor {
        let hash = name.unicodeScalars.reduce(UInt32(5381)) { ($0 &* 33) &+ $1.value }
        return NSColor(calibratedHue: CGFloat(hash % 360) / 360, saturation: 0.55, brightness: 0.75, alpha: 1)
    }
}
