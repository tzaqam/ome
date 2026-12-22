import Testing
@testable import OmeCore

@Suite struct LauncherSearchTests {
    let apps = [
        AndroidApp(name: "Chrome", package: "com.android.chrome", isSystem: true),
        AndroidApp(name: "Kiwi Chrome Lite", package: "com.kiwi.lite", isSystem: false),
        AndroidApp(name: "Cámara", package: "com.sec.android.app.camera", isSystem: true),
        AndroidApp(name: "BBVA México", package: "com.bancomer.mbanking", isSystem: false),
        AndroidApp(name: "Música", package: "com.spotify.music", isSystem: false),
    ]

    @Test func emptyQueryOrdersUserFirst() {
        #expect(LauncherSearch.filter(apps, query: "").map(\.name)
            == ["BBVA México", "Kiwi Chrome Lite", "Música", "Cámara", "Chrome"])
    }

    @Test func accentInsensitive() {
        #expect(LauncherSearch.filter(apps, query: "camara").map(\.name) == ["Cámara"])
    }

    @Test func caseInsensitive() {
        #expect(LauncherSearch.filter(apps, query: "bbva").map(\.name) == ["BBVA México"])
    }

    @Test func prefixBeforeContains() {
        #expect(LauncherSearch.filter(apps, query: "chr").map(\.name) == ["Chrome", "Kiwi Chrome Lite"])
    }

    @Test func matchesPackage() {
        #expect(LauncherSearch.filter(apps, query: "spotify").map(\.name) == ["Música"])
    }

    @Test func trimsSpaces() {
        #expect(LauncherSearch.filter(apps, query: "  bbva ").map(\.name) == ["BBVA México"])
    }
}
