import AppKit
import OmeCore
import OmeUI

private final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

private final class AppItem: NSCollectionViewItem {
    static let id = NSUserInterfaceItemIdentifier("AppItem")
    var menuProvider: (() -> NSMenu?)?
    var onClick: (() -> Void)?
    var isHighlighted = false {
        didSet { updateBackground() }
    }
    var isHovered = false {
        didSet { updateBackground() }
    }

    func updateBackground() {
        let color: NSColor? = isHighlighted ? .controlAccentColor.withAlphaComponent(0.45)
            : isHovered ? .labelColor.withAlphaComponent(0.1) : nil
        view.effectiveAppearance.performAsCurrentDrawingAppearance {
            view.layer?.backgroundColor = color?.cgColor
        }
    }

    override func loadView() {
        let icon = NSImageView()
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        let label = NSTextField(labelWithString: "")
        label.alignment = .center
        label.font = .systemFont(ofSize: 12)
        label.lineBreakMode = .byTruncatingTail
        label.translatesAutoresizingMaskIntoConstraints = false
        let box = ItemView()
        box.wantsLayer = true
        box.layer?.cornerRadius = 10
        box.owner = self
        box.addSubview(icon)
        box.addSubview(label)
        NSLayoutConstraint.activate([
            icon.topAnchor.constraint(equalTo: box.topAnchor, constant: 6),
            icon.centerXAnchor.constraint(equalTo: box.centerXAnchor),
            icon.widthAnchor.constraint(equalToConstant: 60),
            icon.heightAnchor.constraint(equalToConstant: 60),
            label.topAnchor.constraint(equalTo: icon.bottomAnchor, constant: 4),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 4),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -4),
        ])
        view = box
        imageView = icon
        textField = label
    }

    final class ItemView: NSView {
        weak var owner: AppItem?
        override func menu(for event: NSEvent) -> NSMenu? { owner?.menuProvider?() }
        override func mouseDown(with event: NSEvent) {}
        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            owner?.onClick?()
        }
    }
}

private final class RimView: NSView {
    init(radius: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = 1
    }

    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.borderColor = (dark ? NSColor.white.withAlphaComponent(0.22) : NSColor.black.withAlphaComponent(0.16)).cgColor
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

@MainActor
final class LauncherPanel: NSObject, NSCollectionViewDataSource, NSCollectionViewDelegate, NSSearchFieldDelegate {
    var apps: [AndroidApp] = [] {
        didSet {
            refilter()
            preloadIcons()
        }
    }
    var onOpen: (AndroidApp) -> Void = { _ in }
    var isMuted: (String) -> Bool = { _ in false }
    var setMuted: (String, Bool) -> Void = { _, _ in }
    var onAction: (AndroidApp, AppAction) -> Void = { _, _ in }

    private let panel: KeyPanel
    private let search = NSSearchField()
    private let grid = NSCollectionView()
    private var shown: [AndroidApp] = []
    private var icons: [String: NSImage] = [:]

    override init() {
        // The window server derives the shadow from the window's drawn shape, so a clear window whose only content
        // is the rounded glass gets a rounded shadow, as long as it is recomputed after the glass has drawn.
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                         styleMask: [.borderless, .fullSizeContentView],
                         backing: .buffered, defer: true)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false

        let root = NSView()
        let container = NSView()
        let surface: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView()
            glass.cornerRadius = LauncherPanel.radius
            glass.contentView = container
            // Clip every layer to the glass radius; otherwise the square backing shows faintly at the corners.
            glass.wantsLayer = true
            glass.layer?.cornerRadius = LauncherPanel.radius
            glass.layer?.cornerCurve = .continuous
            glass.layer?.masksToBounds = true
            container.wantsLayer = true
            container.layer?.cornerRadius = LauncherPanel.radius
            container.layer?.cornerCurve = .continuous
            container.layer?.masksToBounds = true
            surface = glass
        } else {
            let effect = NSVisualEffectView()
            effect.material = .hudWindow
            effect.state = .active
            effect.wantsLayer = true
            effect.layer?.cornerRadius = LauncherPanel.radius
            effect.layer?.masksToBounds = true
            effect.addSubview(container)
            pin(container, to: effect)
            surface = effect
        }
        let rim = RimView(radius: LauncherPanel.radius)
        for view in [surface, rim] {
            root.addSubview(view)
            pin(view, to: root)
        }
        panel.contentView = root
        let background = container

        search.placeholderString = tr("Buscar", "Search")
        search.delegate = self
        search.translatesAutoresizingMaskIntoConstraints = false

        let layout = NSCollectionViewFlowLayout()
        layout.itemSize = NSSize(width: 104, height: 104)
        layout.minimumInteritemSpacing = 18
        layout.minimumLineSpacing = 22
        layout.sectionInset = NSEdgeInsets(top: 14, left: 28, bottom: 24, right: 28)
        grid.collectionViewLayout = layout
        // The keyboard highlight is drawn by the items themselves: collection-view selection would swallow a
        // click on the already-selected item, and mouse clicks open apps directly.
        grid.isSelectable = false
        grid.backgroundColors = [.clear]
        grid.dataSource = self
        grid.delegate = self
        grid.register(AppItem.self, forItemWithIdentifier: AppItem.id)

        let scroll = NSScrollView()
        scroll.documentView = grid
        // Per-item enter/exit events only fire when the pointer moves, so the item under it is worked out on every move
        // and every scroll.
        scroll.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                              owner: self))
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: scroll.contentView,
                                               queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(search)
        background.addSubview(scroll)
        NSLayoutConstraint.activate([
            search.topAnchor.constraint(equalTo: background.topAnchor, constant: 22),
            search.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            search.widthAnchor.constraint(equalToConstant: 320),
            scroll.topAnchor.constraint(equalTo: search.bottomAnchor, constant: 14),
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: background.bottomAnchor),
        ])
    }

    private static let radius: CGFloat = 26

    private func pin(_ view: NSView, to parent: NSView, inset: CGFloat = 0) {
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
            view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset),
            view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
        ])
    }

    func toggle() {
        if panel.isVisible {
            panel.orderOut(nil)
            return
        }
        search.stringValue = ""
        refilter()
        panel.center()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(search)
        panel.display()
        panel.invalidateShadow()
    }

    private func refilter() {
        shown = LauncherSearch.filter(apps, query: search.stringValue)
        keyboardIndex = 0
        grid.reloadData()
    }

    private func icon(for app: AndroidApp) -> NSImage? {
        icons[app.package]
    }

    /// Off the main thread: shaping icons on first display blocks typing.
    private func preloadIcons() {
        let pending = apps.map(\.package).filter { icons[$0] == nil }
        guard !pending.isEmpty else { return }
        Task.detached(priority: .userInitiated) { [weak self] in
            let store = IconStore.standard
            var ready: [String: Data] = [:]
            for package in pending {
                guard let url = store.iconURL(for: package), let png = try? Data(contentsOf: url),
                      let shaped = try? LetterIcon.macShaped(png, fullBleed: store.isFullBleed(package), pixels: 128, badge: false)
                else { continue }
                ready[package] = shaped
            }
            await self?.installIcons(ready)
        }
    }

    private func installIcons(_ ready: [String: Data]) {
        for (package, data) in ready {
            icons[package] = NSImage(data: data)
        }
        grid.reloadData()
    }

    private var keyboardIndex = 0

    private func openSelected() {
        guard shown.indices.contains(keyboardIndex) else { return }
        open(shown[keyboardIndex])
    }

    private func open(_ app: AndroidApp) {
        panel.orderOut(nil)
        onOpen(app)
    }

    @objc func mouseMoved(with event: NSEvent) { updateHover() }
    @objc func mouseEntered(with event: NSEvent) { updateHover() }
    @objc func mouseExited(with event: NSEvent) { setHovered(nil) }

    private func updateHover() {
        let point = grid.convert(panel.mouseLocationOutsideOfEventStream, from: nil)
        let inside = grid.enclosingScrollView.map { $0.contentView.bounds.contains(grid.convert(point, to: $0.contentView)) } ?? false
        setHovered(inside ? grid.indexPathForItem(at: point) : nil)
    }

    private func setHovered(_ path: IndexPath?) {
        for item in grid.visibleItems() {
            guard let item = item as? AppItem else { continue }
            item.isHovered = path != nil && grid.indexPath(for: item) == path
        }
    }

    private func highlight(_ index: Int) {
        for item in grid.visibleItems() {
            guard let item = item as? AppItem, let path = grid.indexPath(for: item) else { continue }
            item.isHighlighted = path.item == index
        }
    }

    private func moveSelection(by delta: Int) {
        guard !shown.isEmpty else { return }
        let next = max(0, min(shown.count - 1, keyboardIndex + delta))
        keyboardIndex = next
        grid.scrollToItems(at: [IndexPath(item: next, section: 0)], scrollPosition: .nearestHorizontalEdge)
        highlight(next)
    }

    private var columns: Int {
        max(1, Int((grid.bounds.width - 56 + 18) / (104 + 18)))
    }

    func controlTextDidChange(_ obj: Notification) {
        refilter()
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): openSelected()
        case #selector(NSResponder.cancelOperation(_:)): panel.orderOut(nil)
        case #selector(NSResponder.moveDown(_:)): moveSelection(by: columns)
        case #selector(NSResponder.moveUp(_:)): moveSelection(by: -columns)
        case #selector(NSResponder.moveRight(_:)): moveSelection(by: 1)
        case #selector(NSResponder.moveLeft(_:)): moveSelection(by: -1)
        default: return false
        }
        return true
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        shown.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath) -> NSCollectionViewItem {
        let item = collectionView.makeItem(withIdentifier: AppItem.id, for: indexPath)
        let app = shown[indexPath.item]
        item.textField?.stringValue = app.name
        item.imageView?.image = icon(for: app) ?? NSImage(systemSymbolName: "app", accessibilityDescription: nil)
        if let item = item as? AppItem {
            item.menuProvider = { [weak self] in self?.contextMenu(for: app) }
            item.onClick = { [weak self] in self?.open(app) }
            item.isHighlighted = indexPath.item == keyboardIndex
            item.isHovered = false
        }
        return item
    }

    private func contextMenu(for app: AndroidApp) -> NSMenu {
        let menu = NSMenu()
        let muted = isMuted(app.package)
        let item = NSMenuItem(title: muted ? tr("Notificar", "Unmute") : tr("Silenciar", "Mute"), action: #selector(toggleMute(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = app.package
        menu.addItem(item)
        menu.addItem(.separator())
        AppActionMenu.items { [weak self] action in
            self?.panel.orderOut(nil)
            self?.onAction(app, action)
        }.forEach(menu.addItem)
        return menu
    }

    @objc private func toggleMute(_ sender: NSMenuItem) {
        guard let package = sender.representedObject as? String else { return }
        setMuted(package, !isMuted(package))
    }
}
