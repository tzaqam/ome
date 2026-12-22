import AppKit
import OmeUI

public enum Agent {
    @MainActor public static func run(extensions: Extensions?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = StatusMenuController(extensions: extensions)
        let delegate = AgentDelegate(extensions: extensions)
        app.delegate = delegate
        controller.start()
        withExtendedLifetime((controller, delegate)) { app.run() }
    }
}

private final class AgentDelegate: NSObject, NSApplicationDelegate {
    private let extensions: Extensions?

    init(extensions: Extensions?) {
        self.extensions = extensions
    }

    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([any NSUserActivityRestoring]) -> Void) -> Bool {
        MainActor.assumeIsolated { extensions?.continueActivity(userActivity) ?? false }
    }
}
