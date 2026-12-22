import AppKit
import OmeCore

@MainActor public protocol Extensions: AnyObject {
    /// Called whenever the agent refreshes its phones; returning the same item instances leaves the menu untouched.
    func update(_ context: ExtensionContext) -> ExtensionMenu
    func continueActivity(_ activity: NSUserActivity) -> Bool
    func runShim(target: String) -> Bool
}

public struct ExtensionContext {
    public let adb: Adb
    public let devices: [AdbDevice]
    public let active: AdbDevice?
    public let open: @MainActor (ShimSpec) -> Void
    public let select: @MainActor (String) -> Void

    public init(adb: Adb, devices: [AdbDevice], active: AdbDevice?,
                open: @escaping @MainActor (ShimSpec) -> Void, select: @escaping @MainActor (String) -> Void) {
        self.adb = adb
        self.devices = devices
        self.active = active
        self.open = open
        self.select = select
    }
}

public struct ExtensionMenu {
    public var top: [NSMenuItem]
    public var apps: [NSMenuItem]

    public init(top: [NSMenuItem] = [], apps: [NSMenuItem] = []) {
        self.top = top
        self.apps = apps
    }
}
