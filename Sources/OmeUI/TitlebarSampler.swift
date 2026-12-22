import AVFoundation
import AppKit
import CoreImage
import OmeCore

@MainActor
final class TitlebarSampler {
    private let layer: AVSampleBufferDisplayLayer
    private weak var window: NSWindow?
    private var tint = TitlebarTint()
    private var palette: TitlebarPalette
    private var dark: Bool
    private var timer: Timer?
    private var shown: RGB?
    private var fade: Timer?
    private let context = CIContext(options: [.workingColorSpace: NSNull()])

    init(layer: AVSampleBufferDisplayLayer, window: NSWindow) {
        self.layer = layer
        self.window = window
        dark = Self.macIsDark
        palette = TitlebarPalette(stored: Self.stored(dark: dark))
    }

    var initialColor: NSColor? {
        palette.dominant.map { NSColor(srgbRed: $0.red, green: $0.green, blue: $0.blue, alpha: 1) }
    }

    private static var macIsDark: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private static func key(dark: Bool) -> String { dark ? "titlebarColor.dark" : "titlebarColor.light" }

    private static func stored(dark: Bool) -> RGB? {
        UserDefaults.standard.string(forKey: key(dark: dark)).flatMap(RGB.init(hex:))
    }

    func start() {
        if let color = palette.dominant { show(color) }
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        fade?.invalidate()
    }

    private func sample() {
        guard #available(macOS 14.4, *), let window, window.isVisible, window.occlusionState.contains(.visible),
              let buffer = layer.sampleBufferRenderer.displayedPixelBuffer(),
              let row = topRow(buffer) else { return }
        // The phone follows the Mac's appearance, so each appearance has its own learned color.
        if Self.macIsDark != dark {
            dark = Self.macIsDark
            palette = TitlebarPalette(stored: Self.stored(dark: dark))
        }
        let learned = palette.dominant
        guard let color = palette.observe(TopEdge.uniformColor(row)) else { return }
        if let dominant = palette.dominant, dominant != learned {
            UserDefaults.standard.set(dominant.hex, forKey: Self.key(dark: dark))
        }
        show(color)
    }

    private func show(_ color: RGB) {
        guard let target = tint.update(color) else { return }
        fadeTitlebar(to: target)
    }

    /// NSWindow's background color does not animate, so the fade steps it on a short timer.
    private func fadeTitlebar(to target: RGB) {
        fade?.invalidate()
        guard let from = shown else { return paint(target) }
        let started = Date()
        let duration = 0.2
        let fade = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                let progress = min(1, Date().timeIntervalSince(started) / duration)
                self?.paint(from.mixed(with: target, by: progress))
                if progress >= 1 { self?.fade?.invalidate() }
            }
        }
        RunLoop.main.add(fade, forMode: .common)
        self.fade = fade
    }

    private func paint(_ color: RGB) {
        shown = color
        window?.backgroundColor = NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: 1)
        let appearance = NSAppearance(named: color.isDark ? .darkAqua : .aqua)
        if window?.appearance?.name != appearance?.name { window?.appearance = appearance }
    }

    /// Core Image reads the decoder's frames whatever their layout, including the compressed formats the display layer
    /// picks, which cannot be read byte by byte.
    private func topRow(_ buffer: CVPixelBuffer) -> [RGB]? {
        let image = CIImage(cvPixelBuffer: buffer)
        let extent = image.extent
        guard extent.width >= 64, extent.height > 4 else { return nil }
        // Core Image's origin is the bottom-left, so the top rows sit at maxY.
        let strip = CGRect(x: extent.minX, y: extent.maxY - 3, width: extent.width, height: 3)
        guard let columns = CIFilter(name: "CIColumnAverage", parameters: [
            kCIInputImageKey: image, kCIInputExtentKey: CIVector(cgRect: strip),
        ])?.outputImage else { return nil }
        let width = 128
        let scaled = columns.transformed(by: CGAffineTransform(scaleX: CGFloat(width) / extent.width, y: 1))
        var pixels = [UInt8](repeating: 0, count: width * 4)
        context.render(scaled, toBitmap: &pixels, rowBytes: width * 4, bounds: CGRect(x: 0, y: 0, width: width, height: 1),
                       format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return (0..<width).map { x in
            RGB(red: Double(pixels[x * 4]) / 255, green: Double(pixels[x * 4 + 1]) / 255, blue: Double(pixels[x * 4 + 2]) / 255)
        }
    }
}
