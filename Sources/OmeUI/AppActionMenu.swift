import AppKit
import OmeCore

@MainActor
public enum AppActionMenu {
    public static func items(_ actions: [AppAction] = AppAction.allCases,
                             onSelect: @escaping @MainActor (AppAction) -> Void) -> [NSMenuItem] {
        actions.map { action in
            let item = NSMenuItem(title: action.title, action: #selector(ActionTarget.fire(_:)), keyEquivalent: "")
            let target = ActionTarget { onSelect(action) }
            item.target = target
            item.representedObject = target
            return item
        }
    }

    public static func run(_ action: AppAction, appName: String, package: String, isSystem: Bool?,
                           adb: Adb, serial: String) async -> Bool {
        if let confirmation = action.confirmation(appName: appName) {
            let alert = NSAlert()
            alert.messageText = confirmation.message
            alert.alertStyle = .warning
            alert.addButton(withTitle: confirmation.button)
            alert.addButton(withTitle: tr("Cancelar", "Cancel"))
            alert.buttons.first?.hasDestructiveAction = true
            NSApp.activate()
            guard alert.runModal() == .alertFirstButtonReturn else { return false }
        }
        do {
            let system: Bool
            if let isSystem { system = isSystem } else { system = await AppAction.isSystemApp(package, adb: adb, serial: serial) }
            try await action.perform(package: package, isSystem: system, adb: adb, serial: serial)
            return true
        } catch {
            let alert = NSAlert()
            let title = action.title.trimmingCharacters(in: CharacterSet(charactersIn: "…"))
            alert.messageText = tr("No se pudo: \(title)", "Couldn't complete: \(title)")
            alert.informativeText = error.localizedDescription
            NSApp.activate()
            alert.runModal()
            return false
        }
    }
}

/// NSMenuItem holds its target weakly; the item keeps this alive through representedObject.
private final class ActionTarget: NSObject {
    private let handler: @MainActor () -> Void
    init(_ handler: @escaping @MainActor () -> Void) { self.handler = handler }
    @MainActor @objc func fire(_ sender: Any?) { handler() }
}
