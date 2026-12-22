import AppKit
import OmeCore
import OmeUI

@MainActor
final class SetupWindow {
    private let window: NSWindow
    private let bridge = BridgeView()
    private let symbol = NSImageView()
    private let title = NSTextField(wrappingLabelWithString: "")
    private let steps = NSStackView()
    private let button = NSButton(title: "", target: nil, action: nil)
    private let onRetry: () -> Void
    private let onOpenApps: () -> Void
    private var action: SetupGuide.Action?

    init(onRetry: @escaping () -> Void, onOpenApps: @escaping () -> Void) {
        self.onRetry = onRetry
        self.onOpenApps = onOpenApps
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: true)
        window.title = tr("Configurar", "Setup")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false

        let background = NSVisualEffectView()
        background.material = .underWindowBackground
        background.blendingMode = .behindWindow
        background.state = .active

        symbol.symbolConfiguration = .init(pointSize: 28, weight: .regular)
        title.font = .systemFont(ofSize: 17, weight: .semibold)
        title.alignment = .center
        title.isSelectable = true
        steps.orientation = .vertical
        steps.alignment = .leading
        steps.spacing = 6
        button.target = self
        button.action = #selector(runAction)
        button.keyEquivalent = "\r"

        let page = NSStackView(views: [symbol, title, steps])
        page.orientation = .vertical
        page.alignment = .centerX
        page.spacing = 10
        for view in [bridge, page, button] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bridge.topAnchor.constraint(equalTo: background.topAnchor, constant: 24),
            bridge.leadingAnchor.constraint(equalTo: background.leadingAnchor, constant: 24),
            bridge.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -24),
            bridge.heightAnchor.constraint(equalToConstant: 150),
            page.topAnchor.constraint(equalTo: bridge.bottomAnchor, constant: 8),
            page.centerXAnchor.constraint(equalTo: background.centerXAnchor),
            title.widthAnchor.constraint(lessThanOrEqualToConstant: 420),
            button.trailingAnchor.constraint(equalTo: background.trailingAnchor, constant: -20),
            button.bottomAnchor.constraint(equalTo: background.bottomAnchor, constant: -18),
        ])
        window.contentView = background
    }

    var isVisible: Bool { window.isVisible }

    func show() {
        window.center()
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func update(_ status: SetupStatus) {
        bridge.update(status)
        let page = SetupGuide.page(for: status)
        let problem = page.action == .retryCompanion || page.action == .openMacNotifications || !page.steps.isEmpty
        symbol.image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)
        symbol.contentTintColor = problem ? .systemRed : .controlAccentColor
        title.stringValue = page.title
        steps.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, text) in page.steps.enumerated() {
            let line = NSTextField(labelWithString: page.steps.count > 1 ? "\(index + 1).  \(text)" : text)
            line.font = .systemFont(ofSize: 13)
            line.textColor = .secondaryLabelColor
            steps.addArrangedSubview(line)
        }
        action = page.action
        switch page.action {
        case .retryCompanion: button.title = tr("Reintentar", "Retry")
        case .openMacNotifications: button.title = tr("Abrir Ajustes", "Open Settings")
        case .done: button.title = tr("Abrir una app", "Open an App")
        case nil: break
        }
        button.isHidden = page.action == nil
    }

    @objc private func runAction() {
        switch action {
        case .retryCompanion:
            onRetry()
        case .openMacNotifications:
            let id = Bundle.main.bundleIdentifier ?? ""
            let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")!
            NSWorkspace.shared.open(url)
        case .done:
            window.close()
            onOpenApps()
        case nil:
            break
        }
    }
}
