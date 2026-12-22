import Testing
@testable import OmeCore

@Suite struct AppListTests {
    @Test func parsesRealOutput() {
        let out = """
        [server] INFO: Device: [samsung] samsung SM-G975F (Android 12)
        [server] INFO: List of apps:
         * Chrome                         com.android.chrome
         * Clock                          com.sec.android.app.clockpackage
         - BBVA México                    com.bancomer.mbanking
        """
        #expect(AppList.parse(out) == [
            AndroidApp(name: "Chrome", package: "com.android.chrome", isSystem: true),
            AndroidApp(name: "Clock", package: "com.sec.android.app.clockpackage", isSystem: true),
            AndroidApp(name: "BBVA México", package: "com.bancomer.mbanking", isSystem: false),
        ])
    }

    @Test func keepsInnerSpacesAndAccents() {
        #expect(AppList.parse(" - Mis Archivos A/B               com.x.files")
            == [AndroidApp(name: "Mis Archivos A/B", package: "com.x.files", isSystem: false)])
    }

    @Test func nameLongerThanColumn() {
        let name = String(repeating: "x", count: 40)
        #expect(AppList.parse(" * \(name) com.long.app")
            == [AndroidApp(name: name, package: "com.long.app", isSystem: true)])
    }

    @Test func ignoresNoise() {
        #expect(AppList.parse("\n[server] INFO: Processing Android apps...\n   \n").isEmpty)
    }
}
