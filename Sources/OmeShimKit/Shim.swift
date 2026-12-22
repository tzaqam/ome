import AppKit
import OmeCore
import OmeUI

@MainActor
public enum Shim {
    static var controller: AppWindowController?
    private static let delegate = SessionAppDelegate(quitWhenLastWindowCloses: true)

    public static func run(extensions: Extensions?) {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.regular)
        Task { await start(extensions: extensions) }
        NSApplication.shared.run()
    }

    static func start(extensions: Extensions?) async {
        let info = Bundle.main.infoDictionary ?? [:]
        let value = info["OmeTarget"] as? String
        // Android package names always contain a dot, so any other target besides "phone" names an extension's shim.
        if let value, value != "phone", !value.contains(".") {
            if extensions?.runShim(target: value) != true { NSApp.terminate(nil) }
            return
        }
        let title = info["CFBundleDisplayName"] as? String ?? Brand.name
        let target: SessionTarget = value.map { $0 == "phone" ? .mainScreen : .app($0) } ?? .mainScreen
        guard let exe = Adb.locate(),
              let jar = Bundle.main.url(forResource: "scrcpy-server", withExtension: nil) else {
            NSApp.terminate(nil)
            return
        }
        let adb = Adb(executable: exe, runner: SystemProcessRunner())
        let shape = (info["OmeShape"] as? String).flatMap(AppShape.init(rawValue:))
        let (session, help) = AppSupport.makeSession(adb: adb, target: target, serverJar: jar, shape: shape)
        if case let .app(package) = target {
            let handle: @MainActor (AppAction) -> Void = { action in
                Task { await perform(action, package: package, appName: title, adb: adb, session: session) }
            }
            NSApp.mainMenu = AppSupport.makeMainMenu(appName: title, actions: AppActionMenu.items(onSelect: handle))
            let dock = NSMenu()
            dock.addItem(withTitle: tr("Sin barra", "Hide Title Bar"), action: #selector(AppWindowController.toggleTitlebar(_:)), keyEquivalent: "")
            dock.addItem(.separator())
            AppActionMenu.items(onSelect: handle).forEach(dock.addItem)
            delegate.dockMenu = dock
        } else {
            NSApp.mainMenu = AppSupport.makeMainMenu(appName: title)
        }
        let uploader = FileDropUploader(adb: adb) { path in await session.send(.scanFile(path)) }
        let controller = AppWindowController(session: session, title: title,
                                             contentSize: AppSupport.contentSize(for: target, shape: shape),
                                             resizesDisplay: target != .mainScreen,
                                             keepsProportions: shape?.keepsProportions ?? false, uploader: uploader,
                                             help: help)
        Shim.controller = controller
        delegate.dockMenu?.items.first?.target = controller
        controller.start()
        NSApp.activate()
        if case .app = target {
            Task { for await guest in await session.guests { await handOff(guest, adb: adb) } }
        }
    }

    /// Only apps with a launcher entry move: an installer or a system dialog belongs to what this app is doing. The task
    /// goes to the phone's screen first so this window shows its app again; the new window then brings it to its display.
    static func handOff(_ guest: DisplayProbe.Guest, adb: Adb) async {
        guard let serial = await AppSupport.firstUSBSerial(adb),
              let resolved = try? await adb.shell(serial: serial, ["cmd", "package", "resolve-activity", "--brief", "-a",
                                                                   "android.intent.action.MAIN", "-c",
                                                                   "android.intent.category.LAUNCHER", guest.package]),
              resolved.stdout.contains("\(guest.package)/") else { return }
        _ = try? await adb.shell(serial: serial, ["am", "display", "move-stack", "\(guest.rootTaskId)", "0"])
        DistributedNotificationCenter.default().postNotificationName(Brand.openApp, object: guest.package,
                                                                     userInfo: nil, deliverImmediately: true)
    }

    static func perform(_ action: AppAction, package: String, appName: String, adb: Adb,
                        session: ReconnectingSession) async {
        guard let serial = await AppSupport.firstUSBSerial(adb),
              await AppActionMenu.run(action, appName: appName, package: package, isSystem: nil,
                                      adb: adb, serial: serial) else { return }
        if action.relaunches {
            await session.send(.startApp(package))
        }
        if action == .uninstall {
            try? FileManager.default.removeItem(at: Bundle.main.bundleURL)
            DistributedNotificationCenter.default().postNotificationName(Brand.appUninstalled, object: package,
                                                                         userInfo: nil, deliverImmediately: true)
        }
        if action.closesWindow {
            NSApp.terminate(nil)
        }
    }
}
