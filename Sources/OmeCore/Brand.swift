import Foundation

public enum Brand {
    public static let name = "Ome"
    /// Posted by a shim (object: the package) after it uninstalled its app, so the agent drops it from the launcher.
    public static let appUninstalled = Notification.Name("dev.ome.appUninstalled")
    /// Posted by a shim (object: the package) when its app started another app, so the agent opens that app's window.
    public static let openApp = Notification.Name("dev.ome.openApp")
    /// Posted by a shim (object: its bundle identifier, userInfo: `app` and `culprit`) when its window starts or
    /// stops lagging; no `culprit` means it caught up.
    public static let lag = Notification.Name("dev.ome.lag")
}

public let resourceBundle: Bundle = .module
