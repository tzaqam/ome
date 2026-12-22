import AppKit
import Sparkle
import OmeCore

@MainActor
final class AppUpdater: NSObject, @preconcurrency SPUStandardUserDriverDelegate {
    private static var checkTitle: String { tr("Buscar actualizaciones", "Check for Updates") }

    let item = NSMenuItem(title: AppUpdater.checkTitle, action: nil, keyEquivalent: "")
    private var controller: SPUStandardUpdaterController?

    static func start() -> AppUpdater? {
        Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil : AppUpdater()
    }

    private override init() {
        super.init()
        let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
        self.controller = controller
        item.target = controller
        item.action = #selector(SPUStandardUpdaterController.checkForUpdates(_:))
    }

    // Without a Dock icon the update alert can open behind other windows, so the menu says it is waiting too.
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                   state: SPUUserUpdateState) {
        item.title = tr("Instalar actualización", "Install Update")
    }

    func standardUserDriverWillFinishUpdateSession() {
        item.title = Self.checkTitle
    }
}
