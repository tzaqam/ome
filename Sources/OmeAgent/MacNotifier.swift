import AppKit
import OmeCore
import UserNotifications

@MainActor
final class MacNotifier: NSObject, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    private let onOpen: (String) -> Void

    init(onOpen: @escaping (String) -> Void) {
        self.onOpen = onOpen
        super.init()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func show(_ notification: PhoneNotification, icon: URL?) {
        let content = UNMutableNotificationContent()
        content.title = notification.title.isEmpty ? notification.app : "\(notification.app): \(notification.title)"
        content.body = notification.text
        content.threadIdentifier = notification.package
        content.userInfo = ["package": notification.package]
        content.sound = .default
        if let icon, let attachment = Self.attachment(from: icon) {
            content.attachments = [attachment]
        }
        center.add(UNNotificationRequest(identifier: notification.key, content: content, trigger: nil))
    }

    func deliveredKeys(_ completion: @escaping @MainActor (Set<String>) -> Void) {
        center.getDeliveredNotifications { delivered in
            let keys = Set(delivered.map(\.request.identifier))
            Task { @MainActor in completion(keys) }
        }
    }

    func authorized(_ completion: @escaping @MainActor (Bool?) -> Void) {
        center.getNotificationSettings { settings in
            let status = settings.authorizationStatus
            let allowed: Bool? = switch status {
            case .notDetermined: nil
            case .authorized, .provisional, .ephemeral: true
            default: false
            }
            Task { @MainActor in completion(allowed) }
        }
    }

    func remove(key: String) {
        center.removeDeliveredNotifications(withIdentifiers: [key])
    }

    /// The system moves attachment files into its own store, so it gets a copy, never the cached icon.
    private static func attachment(from icon: URL) -> UNNotificationAttachment? {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        guard (try? FileManager.default.copyItem(at: icon, to: copy)) != nil else { return nil }
        return try? UNNotificationAttachment(identifier: "icon", url: copy)
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        let package = response.notification.request.content.userInfo["package"] as? String
        completionHandler()
        guard let package else { return }
        Task { @MainActor in self.onOpen(package) }
    }
}
