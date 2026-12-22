import Foundation

public enum SessionTarget: Equatable, Sendable {
    case app(String)
    case mainScreen
    case service
}

public struct ServerOptions: Sendable {
    public static let serverVersion = "5.0.1"
    static let defaultVideoBitRate = 8_000_000

    public var scid: UInt32
    public var displaySize: (width: Int, height: Int)
    public var dpi: Int = 160
    public var videoBitRate: Int = defaultVideoBitRate
    public var target: SessionTarget
    /// Only for `.service`: without it the phone keeps its sound and the session carries just the clipboard.
    public var playsSoundOnMac = true

    public init(scid: UInt32, displaySize: (width: Int, height: Int), target: SessionTarget) {
        self.scid = scid
        self.displaySize = displaySize
        self.target = target
    }

    public var startApp: String {
        if case let .app(package) = target { return package }
        return ""
    }

    /// The server opens a video or audio socket before the control one, unless it streams neither.
    var hasMediaSocket: Bool { target != .service || playsSoundOnMac }

    private var scidHex: String { String(format: "%08x", scid) }

    /// Unique per session: the server unlinks its own classpath jar when it exits, so a shared path
    /// would break sessions started after the first one closes.
    public var remoteJarPath: String { "/data/local/tmp/ome-scrcpy-\(scidHex).jar" }

    public var socketName: String { "scrcpy_\(scidHex)" }

    /// Options equal to the server defaults are omitted on purpose: Samsung's encoder (One UI 4.1) aborts
    /// when the server's command line is too long. See `commandLineFitsSamsungEncoderLimit`.
    public func appProcessCommand() -> [String] {
        var args = [
            "CLASSPATH=\(remoteJarPath)",
            "app_process", "/", "com.genymobile.scrcpy.Server", Self.serverVersion,
            "scid=\(scidHex)",
            "log_level=info",
        ]
        switch target {
        case .app:
            args += ["audio=false", "tunnel_forward=true",
                     "new_display=\(displaySize.width)x\(displaySize.height)/\(dpi)", "flex_display=true",
                     "stay_awake=true", "clipboard_autosync=false"]
        case .mainScreen:
            args += ["audio=false", "tunnel_forward=true", "display_id=0", "stay_awake=true", "clipboard_autosync=false"]
        case .service:
            args += ["video=false", playsSoundOnMac ? "audio_codec=raw" : "audio=false", "tunnel_forward=true",
                     "clipboard_autosync=true", "power_on=false"]
        }
        if target != .service, videoBitRate != Self.defaultVideoBitRate {
            args.append("video_bit_rate=\(videoBitRate)")
        }
        return args
    }

    public static func randomScid() -> UInt32 {
        UInt32.random(in: 0..<0x8000_0000)
    }
}
