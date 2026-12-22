import AppKit

public enum BrandMark {
    @MainActor public static func image(pointSize: CGFloat = 18, color: NSColor? = nil) -> NSImage {
        let image = NSImage(size: NSSize(width: pointSize, height: pointSize), flipped: true) { rect in
            draw(in: rect, color: color ?? .black, gap: nil)
            return true
        }
        image.isTemplate = color == nil
        image.accessibilityDescription = Brand.name
        return image
    }

    /// Draws into a flipped (y down) context. A nil `gap` cuts the gap out; a color paints it, for marks over a fill.
    static func draw(in rect: NSRect, color: NSColor, gap: NSColor?) {
        // In a 100-unit square: the phone 30×52 and the same rectangle lying down, sharing the bottom-left corner,
        // scaled 1.25 around the center and turned -5° (window) and 4° (phone), as in the app icon.
        let scale = rect.width / 72
        let transform = NSAffineTransform()
        transform.translateX(by: rect.midX, yBy: rect.midY)
        transform.scale(by: scale)
        transform.translateX(by: -50, yBy: -50)
        let window = piece(x: 17.5, y: 45, width: 65, height: 37.5, degrees: -5, transform)
        let phone = piece(x: 17.5, y: 17.5, width: 37.5, height: 65, degrees: 4, transform)
        color.setFill()
        window.fill()
        NSGraphicsContext.saveGraphicsState()
        phone.lineWidth = 3.2 * scale
        if let gap {
            gap.setStroke()
        } else {
            NSGraphicsContext.current?.compositingOperation = .clear
        }
        phone.stroke()
        NSGraphicsContext.restoreGraphicsState()
        color.setFill()
        phone.fill()
    }

    private static func piece(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, degrees: CGFloat,
                              _ transform: NSAffineTransform) -> NSBezierPath {
        let path = NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: 7.5, yRadius: 7.5)
        let turn = NSAffineTransform()
        turn.translateX(by: x + width / 2, yBy: y + height / 2)
        turn.rotate(byDegrees: degrees)
        turn.translateX(by: -(x + width / 2), yBy: -(y + height / 2))
        path.transform(using: turn as AffineTransform)
        path.transform(using: transform as AffineTransform)
        return path
    }
}
