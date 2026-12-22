import Foundation
import Testing
@testable import OmeCore

@Suite struct ServerOptionsTests {
    @Test func commandMatchesExpectedOrder() {
        let o = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .app("com.android.settings"))
        #expect(o.appProcessCommand() == [
            "CLASSPATH=/data/local/tmp/ome-scrcpy-0000abcd.jar",
            "app_process", "/", "com.genymobile.scrcpy.Server", "5.0.1",
            "scid=0000abcd", "log_level=info", "audio=false", "tunnel_forward=true",
            "new_display=1920x1080/160", "flex_display=true",
            "stay_awake=true", "clipboard_autosync=false",
        ])
    }

    @Test func serviceLeavesTheSoundOnThePhone() {
        var o = ServerOptions(scid: 1, displaySize: (0, 0), target: .service)
        #expect(o.appProcessCommand().contains("audio_codec=raw"))
        o.playsSoundOnMac = false
        let args = o.appProcessCommand()
        #expect(args.contains("audio=false"))
        #expect(!args.contains("audio_codec=raw"))
    }

    @Test func nonDefaultBitRateIsPassed() {
        var o = ServerOptions(scid: 1, displaySize: (1920, 1080), target: .app("x"))
        o.videoBitRate = 4_000_000
        #expect(o.appProcessCommand().contains("video_bit_rate=4000000"))
    }

    /// Samsung's ACodec::reconfigEncoder4OtherApps (One UI 4.1) aborts with stack corruption when the server process
    /// command line is long: 271 bytes crashed, 217 bytes worked.
    @Test func commandLineFitsSamsungEncoderLimit() {
        var o = ServerOptions(scid: 0x7fff_ffff, displaySize: (3840, 2160), target: .app("x"))
        o.dpi = 640
        o.videoBitRate = 16_000_000
        let cmdline = o.appProcessCommand().dropFirst().joined(separator: " ")
        #expect(cmdline.utf8.count <= 220)
    }

    @Test func scidIs31Bit() {
        for _ in 0..<1000 {
            #expect(ServerOptions.randomScid() < 0x8000_0000)
        }
    }

    @Test func pathsAreUniquePerScid() {
        let a = ServerOptions(scid: 1, displaySize: (1920, 1080), target: .app("x"))
        let b = ServerOptions(scid: 2, displaySize: (1920, 1080), target: .app("x"))
        #expect(a.remoteJarPath != b.remoteJarPath)
        #expect(a.socketName != b.socketName)
        #expect(a.socketName == "scrcpy_00000001")
    }
}
