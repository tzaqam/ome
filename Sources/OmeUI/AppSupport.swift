import AppKit
import OmeCore

@MainActor
public enum AppSupport {
    public static func makeMainMenu(appName: String, actions: [NSMenuItem] = []) -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        actions.forEach(appMenu.addItem)
        if !actions.isEmpty { appMenu.addItem(.separator()) }
        appMenu.addItem(withTitle: tr("Salir de \(appName)", "Quit \(appName)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let goItem = NSMenuItem()
        let goMenu = NSMenu(title: tr("Ir", "Go"))
        goMenu.addItem(withTitle: tr("Atrás", "Back"), action: #selector(AppWindowController.goBack(_:)), keyEquivalent: "[")
        goItem.submenu = goMenu
        menu.addItem(goItem)
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: tr("Ventana", "Window"))
        windowMenu.addItem(withTitle: tr("Cerrar", "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: tr("Minimizar", "Minimize"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(withTitle: tr("Pantalla completa", "Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
        windowMenu.items.last?.keyEquivalentModifierMask = [.command, .control]
        windowMenu.addItem(withTitle: tr("Sin barra", "Hide Title Bar"), action: #selector(AppWindowController.toggleTitlebar(_:)), keyEquivalent: "")
        windowItem.submenu = windowMenu
        menu.addItem(windowItem)
        return menu
    }

    public static func firstUSBSerial(_ adb: Adb) async -> String? {
        await adb.pickDevice()?.serial
    }

    public static func makeSession(adb: Adb, target: SessionTarget, serverJar: URL,
                                   shape: AppShape? = nil) -> (session: ReconnectingSession, help: PhoneHelp) {
        let displaySize = shape?.displaySize ?? (1920, 1080)
        let serial = SerialBox()
        let binding = BindingBox()
        let session = ReconnectingSession(
            target: target,
            makeSession: {
                let options = ServerOptions(scid: ServerOptions.randomScid(), displaySize: displaySize, target: target)
                return ScrcpySession(adb: adb, serial: serial.value ?? "", options: options, serverJar: serverJar,
                                     forwardRegistry: .standard)
            },
            deviceIsReady: {
                let devices = (try? await adb.devices()) ?? []
                let found = binding.ready(in: devices)
                // Kept while the phone is away, so the window still answers for its own phone, not another one.
                if let found { serial.value = found }
                return found != nil
            },
            appIsInstalled: {
                guard case let .app(package) = target, let s = serial.value else { return true }
                return await adb.hasApp(package, serial: s)
            },
            displayState: { id in
                guard case let .app(package) = target, let s = serial.value,
                      let out = try? await adb.shell(serial: s, ["dumpsys", "activity", "activities"]) else { return .unknown }
                return DisplayProbe.state(of: package, onDisplay: id, dumpsys: out.stdout)
            }
        )
        return (session, PhoneHelp(adb: adb, bound: { serial.value }))
    }

    public static func contentSize(for target: SessionTarget, shape: AppShape? = nil) -> NSSize {
        if target == .mainScreen { return NSSize(width: 360, height: 760) }
        return shape?.windowSize ?? NSSize(width: 1280, height: 720)
    }
}

final class BindingBox: @unchecked Sendable {
    private let lock = NSLock()
    private var binding = DeviceBinding()
    func ready(in devices: [AdbDevice]) -> String? {
        let preferred = DevicePicker.preferredSerial
        return lock.withLock { binding.ready(in: devices, preferred: preferred) }
    }
}

final class SerialBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: String?
    var value: String? {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

public final class SessionAppDelegate: NSObject, NSApplicationDelegate {
    private let quitWhenLastWindowCloses: Bool
    public var dockMenu: NSMenu?

    public init(quitWhenLastWindowCloses: Bool) {
        self.quitWhenLastWindowCloses = quitWhenLastWindowCloses
    }

    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated { SessionTerminator.shared.terminate(sender) }
    }

    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        dockMenu
    }

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        quitWhenLastWindowCloses
    }
}
