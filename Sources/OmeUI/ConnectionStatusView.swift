import AppKit
import OmeCore

@MainActor
public final class ConnectionStatusView: NSView {
    public struct Action {
        public let title: String
        public let run: @MainActor () -> Void

        public init(title: String, run: @escaping @MainActor () -> Void) {
            self.title = title
            self.run = run
        }
    }

    private let bridge = BridgeView(compact: true)
    private let message = NSTextField(wrappingLabelWithString: "")
    private let button = NSButton(title: "", target: nil, action: nil)
    private var action: Action?

    public init(material: NSVisualEffectView.Material = .hudWindow) {
        super.init(frame: .zero)
        let background = NSVisualEffectView()
        background.material = material
        background.blendingMode = material == .menu ? .behindWindow : .withinWindow
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = material == .menu ? 0 : 14
        message.font = .systemFont(ofSize: 13, weight: .semibold)
        message.alignment = .center
        message.maximumNumberOfLines = 3
        button.bezelStyle = .rounded
        button.target = self
        button.action = #selector(runAction)
        button.controlSize = .regular

        let stack = NSStackView(views: [bridge, message, button])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 14, right: 16)
        for view in [background, stack] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            background.topAnchor.constraint(equalTo: topAnchor),
            background.bottomAnchor.constraint(equalTo: bottomAnchor),
            background.leadingAnchor.constraint(equalTo: leadingAnchor),
            background.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            bridge.widthAnchor.constraint(equalToConstant: 280),
            bridge.heightAnchor.constraint(equalToConstant: 64),
            message.widthAnchor.constraint(lessThanOrEqualToConstant: 280),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func show(status: SetupStatus, message text: String?, isError: Bool = true, action: Action? = nil) {
        bridge.update(status)
        message.stringValue = text ?? ""
        message.isHidden = text == nil
        message.textColor = isError ? .systemRed : .labelColor
        self.action = action
        button.title = action?.title ?? ""
        button.isHidden = action == nil
        isHidden = false
    }

    public func hide() {
        isHidden = true
    }

    @objc private func runAction() {
        action?.run()
    }
}
