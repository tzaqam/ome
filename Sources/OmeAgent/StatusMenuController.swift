import AppKit
import OSLog
import OmeCore
import OmeUI

private let log = Logger(subsystem: "dev.ome.Ome", category: "companion")

@MainActor
final class StatusMenuController: NSObject {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let headerItem = NSMenuItem(title: tr("Sin teléfono", "No Phone"), action: nil, keyEquivalent: "")
    private let statusViewItem = NSMenuItem()
    private let statusView = ConnectionStatusView(material: .menu)
    private let phoneItem = NSMenuItem(title: tr("Teléfono", "Phone"), action: #selector(openPhone), keyEquivalent: "")
    private let appsItem = NSMenuItem(title: "Apps", action: #selector(showLauncher), keyEquivalent: " ")
    private let launcher = LauncherPanel()
    private lazy var unlocker = adb.map(Unlocker.init)
    private let forgetPinItem = NSMenuItem(title: tr("Olvidar PIN", "Forget PIN"), action: #selector(forgetPin), keyEquivalent: "")
    private let setupItem = NSMenuItem(title: tr("Configurar", "Setup"), action: #selector(showSetup), keyEquivalent: "")
    private let updater = AppUpdater.start()
    private lazy var setupWindow = SetupWindow(onRetry: { [weak self] in self?.retryCompanion() },
                                               onOpenApps: { [weak self] in self?.launcher.toggle() })
    private var setup = SetupStatus(adbFound: false, phone: .missing, companion: .waiting, macNotifications: nil)
    private var hotKey: HotKey?
    private let adb: Adb?
    private let builder: ShimBundleBuilder?
    private var serial: String?
    private var unlinked: Set<String> = []
    private var linkedSerial: String?
    private var apps: [AndroidApp] = []
    private var pendingOpen: String?
    private var tracker = AppListTracker()
    private let companion = CompanionServer()
    private var service: ServiceController?
    private var lagging: [(id: String, message: String)] = []
    private var feed = NotificationFeed(muted: Set(UserDefaults.standard.stringArray(forKey: "mutedPackages") ?? []))
    /// UNUserNotificationCenter throws without an app bundle, as under `swift run`.
    private lazy var notifier: MacNotifier? = Bundle.main.bundleIdentifier == nil ? nil : MacNotifier { [weak self] package in
        self?.openPackage(package)
    }
    private var companionSerial: String?
    private var companionRetry = CompanionRetry()
    private var helloDeadline: Date?
    private var manufacturer: String?
    private var phoneSearch = PhoneSearch()
    private var nightMode = NightModeSync()
    private let volume = VolumeItem()
    private let sound = SoundItem()
    private let soundRoutes = SoundRoutes()
    private var lastVolumeChange = Date.distantPast
    private var appearanceObservation: NSKeyValueObservation?
    private let extensions: Extensions?
    private var proMenu = ExtensionMenu()

    private static let supportDirectory = FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Brand.name)
    private static let appsCache = AppList.cacheURL
    private static let shimDirectory = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Applications/\(Brand.name)")

    init(extensions: Extensions?) {
        self.extensions = extensions
        Adb.shareBundled()
        adb = Adb.locate().map { Adb(executable: $0, runner: SystemProcessRunner()) }
        if let shim = Self.resource("OmeShim"), let jar = Self.resource("scrcpy-server") {
            builder = ShimBundleBuilder(shimExecutable: shim, serverJar: jar, directory: Self.shimDirectory,
                                        runner: SystemProcessRunner(), icons: .standard)
        } else {
            builder = nil
        }
        super.init()
        statusItem.button?.image = BrandMark.image()
        headerItem.isEnabled = false
        statusViewItem.view = statusView
        menu.addItem(statusViewItem)
        phoneItem.target = self
        appsItem.target = self
        appsItem.keyEquivalentModifierMask = [.control, .option]
        menu.addItem(headerItem)
        menu.addItem(sound.item)
        menu.addItem(volume.item)
        menu.addItem(phoneItem)
        menu.addItem(appsItem)
        forgetPinItem.target = self
        menu.addItem(forgetPinItem)
        setupItem.target = self
        menu.addItem(setupItem)
        if let updater { menu.addItem(updater.item) }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: tr("Salir", "Quit"), action: #selector(quitAll), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        menu.autoenablesItems = false
        statusItem.menu = menu
        apps = Self.loadCachedApps()
        rebuildAppsMenu()
        refreshEnabled()
    }

    func start() {
        setup.adbFound = adb != nil
        if !UserDefaults.standard.bool(forKey: "setupCompleted") { showSetup() }
        guard let adb else {
            headerItem.title = tr("Falta adb", "adb Missing")
            return
        }
        cleanStaleForwards(adb)
        if let builder {
            Task { _ = try? await builder.refreshInstalled() }
        }
        if let jar = Self.resource("scrcpy-server") {
            service = ServiceController(adb: adb, serverJar: jar, routes: soundRoutes)
            service?.start()
        }
        notifier?.deliveredKeys { [weak self] keys in self?.feed.seed(deliveredKeys: keys) }
        launcher.onOpen = { [weak self] app in self?.open(.app(app)) }
        launcher.isMuted = { [weak self] package in self?.mutedPackages.contains(package) ?? false }
        launcher.setMuted = { [weak self] package, muted in self?.setMuted(package, muted) }
        launcher.onAction = { [weak self] app, action in self?.perform(action, on: app) }
        DistributedNotificationCenter.default().addObserver(forName: Brand.appUninstalled, object: nil, queue: .main) { [weak self] note in
            guard let package = note.object as? String else { return }
            MainActor.assumeIsolated { self?.forget(package: package) }
        }
        DistributedNotificationCenter.default().addObserver(forName: Brand.openApp, object: nil, queue: .main) { [weak self] note in
            guard let package = note.object as? String else { return }
            MainActor.assumeIsolated { self?.openStarted(package: package) }
        }
        DistributedNotificationCenter.default().addObserver(forName: Brand.lag, object: nil, queue: .main) { [weak self] note in
            guard let id = note.object as? String else { return }
            let culprit = (note.userInfo?["culprit"] as? String).flatMap(LagCulprit.init(rawValue:))
            let message = (note.userInfo?["app"] as? String).flatMap { culprit?.message(for: $0) }
            MainActor.assumeIsolated { self?.setLagging(id, message) }
        }
        // A window that crashes never says it caught up.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didTerminateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard let id = app?.bundleIdentifier else { return }
            MainActor.assumeIsolated { self?.setLagging(id, nil) }
        }
        hotKey = .controlOptionSpace { [weak self] in
            guard let self, self.appsItem.isEnabled else { return }
            self.launcher.toggle()
        }
        sound.onChange = { [weak self] output in
            guard let self, let serial = linkedSerial else { return }
            Task { await self.playSound(soundRoutes.update(serial: serial) { $0.choose(output) }, serial: serial) }
        }
        volume.onChange = { [weak self] level in
            guard let self else { return }
            lastVolumeChange = Date()
            Task { await self.companion.send(.setVolume(level: level)) }
        }
        startCompanionLink()
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in await self?.syncNightMode(adb) }
        }
        Task {
            while true {
                await poll(adb)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func poll(_ adb: Adb) async {
        let devices = (try? await adb.devices()) ?? []
        let device = DevicePicker.pick(devices)
        headerItem.title = device.map { $0.model ?? $0.serial } ?? tr("Sin teléfono", "No Phone")
        serial = device?.serial
        if let extensions {
            placeExtensionMenu(extensions.update(ExtensionContext(adb: adb, devices: devices, active: device,
                                               open: { [weak self] in self?.open($0) },
                                               select: { [weak self] in self?.switchPhone(to: $0) })))
        }
        await keepOnlyActiveLinked(adb, devices)
        await syncNightMode(adb)
        setup.phone = PhoneState.from(devices, preferred: DevicePicker.preferredSerial)
        let firstUse = !UserDefaults.standard.bool(forKey: "setupCompleted") || setupWindow.isVisible
        setup.phoneSearchExpired = phoneSearch.expired(phone: setup.phone, firstUse: firstUse, at: Date())
        refreshSetup()
        refreshEnabled()
        if serial != companionSerial {
            if let previous = companionSerial { unlocker?.connectionEnded(serial: previous) }
            companionSerial = serial
            manufacturer = nil
            retryCompanion()
            if let serial { await unlockIfNeeded(serial: serial) }
        }
        if let serial { await keepCompanion(adb: adb, serial: serial) }
        guard let jar = Self.resource("scrcpy-server") else { return }
        let current = serial
        var tracker = self.tracker
        let fetched = await tracker.update(serial: current, fetch: {
            try await AppList.fetch(adb: adb, serial: current ?? "", serverJar: jar)
        })
        self.tracker = tracker
        if let fetched {
            apps = fetched
            Self.saveCachedApps(fetched)
            rebuildAppsMenu()
        }
    }

    private func syncNightMode(_ adb: Adb) async {
        let dark = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        guard let serial, nightMode.needsApply(serial: serial, dark: dark) else { return }
        if (try? await adb.shellResult(serial: serial, NightModeSync.command(dark: dark)))?.status != 0 {
            nightMode.failed()
        }
    }

    /// Every companion dials the same Mac port, so only the active phone keeps its tunnel; otherwise
    /// notifications and the app list would come from whichever phone connected last.
    private func keepOnlyActiveLinked(_ adb: Adb, _ devices: [AdbDevice]) async {
        guard let serial else { return }
        if linkedSerial != serial {
            linkedSerial = serial
            unlinked = []
            await companion.disconnectClient()
        }
        for other in DevicePicker.others(devices, active: serial) where !unlinked.contains(other) {
            try? await adb.removeReverse(serial: other, devicePort: CompanionInstaller.port)
            unlinked.insert(other)
        }
        unlinked.formIntersection(devices.map(\.serial))
    }

    private func placeExtensionMenu(_ next: ExtensionMenu) {
        if !Self.same(next.top, proMenu.top) {
            proMenu.top.forEach(menu.removeItem)
            let top = next.top.isEmpty ? [] : next.top + [.separator()]
            for (index, item) in top.enumerated() { menu.insertItem(item, at: 1 + index) }
            proMenu.top = top
            headerItem.isHidden = !top.isEmpty
        }
        if !Self.same(next.apps, proMenu.apps) {
            proMenu.apps.forEach(menu.removeItem)
            let start = menu.index(of: appsItem) + 1
            for (index, item) in next.apps.enumerated() { menu.insertItem(item, at: start + index) }
            proMenu.apps = next.apps
        }
    }

    /// The trailing separator the agent adds to `top` is not part of what the extensions returned.
    private static func same(_ new: [NSMenuItem], _ placed: [NSMenuItem]) -> Bool {
        let placedItems = placed.last?.isSeparatorItem == true ? Array(placed.dropLast()) : placed
        return new.count == placedItems.count && zip(new, placedItems).allSatisfy { $0 === $1 }
    }

    private func switchPhone(to chosen: String) {
        guard chosen != serial else { return }
        DevicePicker.setPreferredSerial(chosen)
        NSWorkspace.shared.runningApplications.filter {
            ($0.bundleIdentifier ?? "").hasPrefix("dev.ome.") && $0 != NSRunningApplication.current
        }.forEach { $0.terminate() }
        apps = []
        rebuildAppsMenu()
        Task {
            await service?.stop()
            service?.start()
        }
    }

    private func keepCompanion(adb: Adb, serial: String) async {
        guard setup.companion != .linked else { return }
        let now = Date()
        if let deadline = helloDeadline {
            guard now >= deadline else { return }
            helloDeadline = nil
            companionRetry.failed(at: now)
            setup.companion = .failed(tr("La app de apoyo no responde", "The companion app isn't responding"))
            refreshSetup()
            return
        }
        guard companionRetry.shouldTry(at: now) else { return }
        let outcome = await ensureCompanion(adb: adb, serial: serial)
        log.notice("ensure companion \(String(describing: outcome), privacy: .public)")
        guard serial == companionSerial, setup.companion != .linked else { return }
        switch outcome {
        case .ready:
            helloDeadline = Date() + CompanionRetry.helloTimeout
        case let .failed(reason, code):
            if manufacturer == nil { manufacturer = await ManufacturerHints.manufacturer(adb: adb, serial: serial) }
            companionRetry.failed(at: Date())
            setup.companion = .failed(ManufacturerHints.installBlocked(manufacturer: manufacturer ?? "", code: code) ?? reason)
            refreshSetup()
        }
    }

    private func companionInstalling(serial: String) {
        guard serial == companionSerial, setup.companion == .waiting else { return }
        setup.companion = .installing
        refreshSetup()
    }

    func retryCompanion() {
        companionRetry.reset()
        helloDeadline = nil
        if setup.companion != .linked { setup.companion = .waiting }
        refreshSetup()
    }

    private func ensureCompanion(adb: Adb, serial: String) async -> CompanionInstaller.Outcome {
        guard let apk = Self.resource("companion.apk"),
              let versionFile = Self.resource("companion.version"),
              let text = try? String(contentsOf: versionFile, encoding: .utf8),
              let version = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return .failed(reason: tr("No se pudo instalar la app de apoyo", "Couldn't install the companion app"), code: nil)
        }
        return await CompanionInstaller(adb: adb, apk: apk, bundledVersion: version).ensure(serial: serial) { [weak self] in
            await self?.companionInstalling(serial: serial)
        }
    }

    private func startCompanionLink() {
        Task {
            do {
                try await companion.start()
            } catch {
                return
            }
            Task {
                for await connected in await companion.connections {
                    log.notice("companion \(connected ? "connected" : "disconnected", privacy: .public)")
                    setup.companion = connected ? .linked : .waiting
                    helloDeadline = nil
                    companionRetry.reset()
                    if !connected {
                        volume.hide()
                        sound.hide()
                    }
                    refreshSetup()
                }
            }
            for await message in await companion.messages {
                await handle(message)
            }
        }
    }

    private func handle(_ message: CompanionMessage) async {
        switch message {
        case let .volume(level, max):
            // Every slider step comes back from the phone a moment later; applying those echoes mid-drag would make
            // the knob jump back under the pointer.
            if Date().timeIntervalSince(lastVolumeChange) > 0.8 { volume.show(level: level, max: max) }
        case let .speaker(connected):
            guard let serial = linkedSerial else { break }
            await playSound(soundRoutes.update(serial: serial) { $0.speakerChanged(connected: connected) }, serial: serial)
        case .setVolume, .playOn:
            break
        case let .hello(version, appVersion):
            log.notice("hello protocol \(version) app \(appVersion)")
            await companion.send(.listApps)
        case let .apps(companionApps):
            try? IconStore.standard.save(companionApps)
            apps = companionApps.map { AndroidApp(name: $0.name, package: $0.package, isSystem: $0.isSystem) }
            Self.saveCachedApps(apps)
            rebuildAppsMenu()
            if let package = pendingOpen, let app = apps.first(where: { $0.package == package }) {
                pendingOpen = nil
                open(.app(app))
            }
            // Rebuilding shims runs iconutil per app; keep it off the message loop so notifications are not delayed.
            if let builder {
                Task { _ = try? await builder.refreshInstalled() }
            }
        case .notificationPosted, .notificationRemoved, .sync:
            for action in feed.handle(message) {
                switch action {
                case let .show(notification):
                    log.notice("show \(notification.package, privacy: .public) \(notification.key, privacy: .public)")
                    notifier?.show(notification, icon: IconStore.standard.iconURL(for: notification.package))
                case let .remove(key):
                    log.notice("remove \(key, privacy: .public)")
                    notifier?.remove(key: key)
                }
            }
        case .listApps:
            break
        }
    }

    private func cleanStaleForwards(_ adb: Adb) {
        let stale = ForwardRegistry.standard.takeStale(isRunning: { kill($0, 0) == 0 })
        Task {
            for entry in stale {
                try? await adb.removeForward(serial: entry.serial, localPort: entry.port)
            }
        }
    }

    private func refreshEnabled() {
        let usable = adb != nil && builder != nil && serial != nil
        phoneItem.isEnabled = usable
        forgetPinItem.isHidden = serial.map { PinStore.read(serial: $0) == nil } ?? true
        appsItem.isEnabled = usable && !apps.isEmpty
    }

    private func rebuildAppsMenu() {
        launcher.apps = apps
        refreshEnabled()
    }

    private func unlockIfNeeded(serial: String) async {
        guard let unlocker else { return }
        let stored = PinStore.read(serial: serial)
        let result = await unlocker.unlockOnce(serial: serial, pin: stored)
        log.notice("unlock \(String(describing: result), privacy: .public)")
        let decision = UnlockPolicy.next(after: result, hadStoredPin: stored != nil)
        if decision.forgetStoredPin { PinStore.forget(serial: serial) }
        refreshEnabled()
        guard decision.askUser, let pin = askForPin() else { return }
        PinStore.save(pin, serial: serial)
        unlocker.connectionEnded(serial: serial)
        _ = await unlocker.unlockOnce(serial: serial, pin: pin)
        refreshEnabled()
    }

    private func askForPin() -> String? {
        let alert = NSAlert()
        alert.messageText = tr("PIN del teléfono", "Phone PIN")
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: tr("Guardar", "Save"))
        alert.addButton(withTitle: tr("Cancelar", "Cancel"))
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty else { return nil }
        return field.stringValue
    }

    @objc private func showSetup() {
        setupWindow.update(setup)
        setupWindow.show()
    }

    private func refreshSetup() {
        guard let notifier else {
            applySetup()
            return
        }
        notifier.authorized { [weak self] allowed in
            self?.setup.macNotifications = allowed
            self?.applySetup()
        }
    }

    private func applySetup() {
        if setup.isComplete { UserDefaults.standard.set(true, forKey: "setupCompleted") }
        if setupWindow.isVisible { setupWindow.update(setup) }
        showBadge(MenuBarBadge.for(setup))
    }

    private func setLagging(_ id: String, _ message: String?) {
        let was = lagging.map(\.message)
        lagging.removeAll { $0.id == id }
        if let message { lagging.append((id, message)) }
        if lagging.map(\.message) != was { applySetup() }
    }

    private func showBadge(_ badge: MenuBarBadge) {
        guard let button = statusItem.button else { return }
        let phone = BrandMark.image()
        button.appearsDisabled = badge == .dimmed
        let slow = lagging.last?.message
        if badge != .attention, slow != nil {
            button.image = BrandMark.image(color: .systemOrange)
        } else if badge == .attention {
            let size = phone.size
            let dotted = NSImage(size: size, flipped: false) { rect in
                let tinted = phone.copy() as! NSImage
                tinted.isTemplate = true
                NSColor.labelColor.set()
                tinted.draw(in: rect)
                rect.fill(using: .sourceAtop)
                NSColor.systemOrange.setFill()
                NSBezierPath(ovalIn: NSRect(x: rect.maxX - 6, y: rect.maxY - 6, width: 6, height: 6)).fill()
                return true
            }
            dotted.isTemplate = false
            button.image = dotted
        } else {
            button.image = phone
        }
        let message = badge == .attention ? setup.blockingError : nil
        statusView.show(status: setup, message: message ?? slow, isError: message != nil,
                        action: message == nil ? nil : .init(title: tr("Arreglar", "Fix")) { [weak self] in
                            self?.menu.cancelTracking()
                            self?.showSetup()
                        })
        statusView.frame.size = statusView.fittingSize
    }

    @objc private func forgetPin() {
        guard let serial else { return }
        PinStore.forget(serial: serial)
        refreshEnabled()
    }

    @objc private func showLauncher() {
        launcher.toggle()
    }

    func openPackage(_ package: String) {
        let app = apps.first(where: { $0.package == package }) ?? AndroidApp(name: package, package: package, isSystem: false)
        open(.app(app))
    }

    private func playSound(_ route: SoundRoute, serial: String) async {
        sound.show(route.output)
        await companion.send(.playOn(route.output))
        await service?.soundRouteChanged(serial: serial)
    }

    var mutedPackages: Set<String> { feed.muted }

    func setMuted(_ package: String, _ muted: Bool) {
        if muted { feed.muted.insert(package) } else { feed.muted.remove(package) }
        UserDefaults.standard.set(Array(feed.muted).sorted(), forKey: "mutedPackages")
    }

    private func perform(_ action: AppAction, on app: AndroidApp) {
        guard let adb, let serial else { return }
        Task {
            guard await AppActionMenu.run(action, appName: app.name, package: app.package, isSystem: app.isSystem,
                                          adb: adb, serial: serial) else { return }
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: ShimSpec.app(app).bundleIdentifier)
            if action.closesWindow || action.relaunches {
                running.forEach { $0.terminate() }
            }
            if action == .uninstall {
                try? builder?.remove(.app(app))
                forget(package: app.package)
            }
            if action.relaunches {
                // The open window shows a stopped app; a fresh shim session launches it again.
                for _ in 0..<30 where running.contains(where: { !$0.isTerminated }) {
                    try? await Task.sleep(for: .milliseconds(100))
                }
                open(.app(app))
            }
        }
    }

    /// An app just installed is not in the list yet; the companion's next app list (with its icon) opens it.
    private func openStarted(package: String) {
        if let app = apps.first(where: { $0.package == package }) {
            open(.app(app))
        } else {
            pendingOpen = package
            Task { await companion.send(.listApps) }
        }
    }

    private func forget(package: String) {
        apps.removeAll { $0.package == package }
        Self.saveCachedApps(apps)
        rebuildAppsMenu()
    }

    @objc private func openPhone() {
        open(.phoneScreen)
    }

    private func open(_ spec: ShimSpec) {
        guard let builder else { return }
        Task {
            do {
                let url = builder.needsBuild(spec) ? try await builder.build(spec) : builder.bundleURL(for: spec)
                _ = try await NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                NSAlert(error: error).runModal()
            }
        }
    }

    @objc private func quitAll() {
        let shims = NSWorkspace.shared.runningApplications.filter {
            ($0.bundleIdentifier ?? "").hasPrefix("dev.ome.") && $0 != NSRunningApplication.current
        }
        shims.forEach { $0.terminate() }
        Task {
            await service?.stop()
            for _ in 0..<30 where shims.contains(where: { !$0.isTerminated }) {
                try? await Task.sleep(for: .milliseconds(100))
            }
            NSApp.terminate(nil)
        }
    }

    /// Inside Ome.app resources live in Contents/Resources; under `swift run` they sit next to the executable.
    private static func resource(_ name: String) -> URL? {
        if let url = Bundle.main.url(forResource: name, withExtension: nil) { return url }
        if name == "scrcpy-server" { return resourceBundle.url(forResource: name, withExtension: nil) }
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent(name)
        return sibling.flatMap { FileManager.default.isExecutableFile(atPath: $0.path) ? $0 : nil }
    }

    private static func loadCachedApps() -> [AndroidApp] {
        AppList.loadCached()
    }

    private static func saveCachedApps(_ apps: [AndroidApp]) {
        try? FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(apps).write(to: appsCache, options: .atomic)
    }
}
