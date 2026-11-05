import Testing
@testable import OmeCore

@Suite struct ServerTargetTests {
    @Test func mainScreenCommand() {
        let o = ServerOptions(scid: 0x7fff_ffff, displaySize: (1920, 1080), target: .mainScreen)
        let cmd = o.appProcessCommand()
        #expect(cmd.contains("display_id=0"))
        #expect(cmd.contains("stay_awake=true"))
        #expect(!cmd.contains { $0.hasPrefix("new_display") || $0.hasPrefix("flex_display") })
        #expect(cmd.dropFirst().joined(separator: " ").utf8.count <= 220)
    }

    @Test func appTargetUnchanged() {
        let o = ServerOptions(scid: 0x0000abcd, displaySize: (1920, 1080), target: .app("com.android.settings"))
        #expect(o.appProcessCommand() == [
            "CLASSPATH=/data/local/tmp/ome-scrcpy-0000abcd.jar",
            "app_process", "/", "com.genymobile.scrcpy.Server", "5.0.1",
            "scid=0000abcd", "log_level=info", "audio=false", "tunnel_forward=true",
            "new_display=1920x1080/160", "flex_display=true",
            "stay_awake=true", "clipboard_autosync=false",
        ])
    }

    @Test func serviceCommand() {
        let o = ServerOptions(scid: 0x7fff_ffff, displaySize: (0, 0), target: .service)
        let cmd = o.appProcessCommand()
        #expect(cmd.contains("video=false"))
        #expect(cmd.contains("audio_codec=raw"))
        #expect(cmd.contains("clipboard_autosync=true"))
        #expect(!cmd.contains("audio=false"))
        #expect(!cmd.contains { $0.hasPrefix("new_display") || $0.hasPrefix("display_id") })
        #expect(cmd.dropFirst().joined(separator: " ").utf8.count <= 220)
    }
}
