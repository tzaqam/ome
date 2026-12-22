import Foundation

public struct RGB: Equatable, Sendable {
    public var red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var luminance: Double {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// 0.18 is where black and white text have equal contrast against the color.
    public var isDark: Bool { luminance < 0.18 }
}

public struct TitlebarTint: Sendable {
    public private(set) var current: RGB?

    public init() {}

    public mutating func update(_ sample: RGB) -> RGB? {
        if let current, current.distance(to: sample) < 0.04 {
            return nil
        }
        current = sample
        return sample
    }
}

extension RGB {
    public func mixed(with other: RGB, by fraction: Double) -> RGB {
        RGB(red: red + (other.red - red) * fraction,
            green: green + (other.green - green) * fraction,
            blue: blue + (other.blue - blue) * fraction)
    }

    func distance(to other: RGB) -> Double {
        max(abs(red - other.red), abs(green - other.green), abs(blue - other.blue))
    }
}

public enum TopEdge {
    public static func uniformColor(_ row: [RGB], segments: Int = 8) -> RGB? {
        guard row.count >= segments else { return nil }
        let size = row.count / segments
        let averages = (0..<segments).map { index in
            let slice = row[(index * size)..<((index + 1) * size)]
            let count = Double(slice.count)
            return RGB(red: slice.map(\.red).reduce(0, +) / count,
                       green: slice.map(\.green).reduce(0, +) / count,
                       blue: slice.map(\.blue).reduce(0, +) / count)
        }
        func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        let center = RGB(red: median(averages.map(\.red)), green: median(averages.map(\.green)), blue: median(averages.map(\.blue)))
        // An icon or a title touching the edge spoils a couple of segments, not most of them.
        let agreeing = averages.filter { $0.distance(to: center) < 0.06 }
        return agreeing.count * 4 >= segments * 3 ? center : nil
    }
}

public struct TitlebarPalette: Sendable {
    /// A remembered color stands for this many samples (about six seconds), so a short visit to another screen
    /// does not replace it.
    static let storedWeight = 30

    public private(set) var dominant: RGB?
    private var counts: [Bucket: Int] = [:]
    private var latest: [Bucket: RGB] = [:]

    public init(stored: RGB?) {
        guard let stored else { return }
        dominant = stored
        counts[Bucket(stored)] = Self.storedWeight
        latest[Bucket(stored)] = stored
    }

    public mutating func observe(_ edge: RGB?) -> RGB? {
        guard let edge else { return dominant }
        if let dominant, Self.isDimmed(edge, from: dominant) { return edge }
        let bucket = Bucket(edge)
        counts[bucket, default: 0] += 1
        latest[bucket] = edge
        let currentCount = dominant.map { counts[Bucket($0)] ?? 0 } ?? 0
        if counts[bucket, default: 0] > currentCount { dominant = edge }
        return dominant
    }

    /// Android dims behind a dialog by drawing translucent black over the app, which scales every channel by the
    /// same factor.
    static func isDimmed(_ color: RGB, from base: RGB) -> Bool {
        let baseSum = base.red + base.green + base.blue
        guard baseSum > 0.1 else { return false }
        let factor = (color.red + color.green + color.blue) / baseSum
        guard (0.25...0.9).contains(factor) else { return false }
        let scaled = RGB(red: base.red * factor, green: base.green * factor, blue: base.blue * factor)
        return scaled.distance(to: color) < 0.04
    }

    private struct Bucket: Hashable, Sendable {
        let red, green, blue: Int

        init(_ color: RGB) {
            red = Int((color.red * 31).rounded())
            green = Int((color.green * 31).rounded())
            blue = Int((color.blue * 31).rounded())
        }
    }
}

extension RGB {
    public var hex: String {
        String(format: "%02X%02X%02X", Int((red * 255).rounded()), Int((green * 255).rounded()), Int((blue * 255).rounded()))
    }

    public init?(hex: String) {
        guard hex.count == 6, let value = Int(hex, radix: 16) else { return nil }
        self.init(red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255, blue: Double(value & 0xFF) / 255)
    }
}
