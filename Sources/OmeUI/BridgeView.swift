import AppKit
import OmeCore

@MainActor
public final class BridgeView: NSView {
    private struct Metrics {
        let mac: CGFloat, phone: CGFloat, station: CGFloat, line: CGFloat, inset: CGFloat, labels: Bool

        static let regular = Metrics(mac: 46, phone: 40, station: 18, line: 4, inset: 64, labels: true)
        static let compact = Metrics(mac: 22, phone: 20, station: 11, line: 2.5, inset: 22, labels: false)
    }

    private let metrics: Metrics
    private let mac = NSImageView()
    private let phone = NSImageView()
    private let bell = NSImageView()
    private let phoneName = NSTextField(labelWithString: "")
    private let base = CAShapeLayer()
    private let lit = CAShapeLayer()
    private let plug = CALayer()
    private let plugBody = CAShapeLayer()
    private let plugTip = CAShapeLayer()
    /// Share of the cable left of the unplugged connector; the rest only shows once the plug is in.
    private var unpluggedShare: CGFloat = 1
    private var plugTravel: CGFloat = 0
    private var stations: [(icon: NSImageView, label: NSTextField)] = []
    private var status: SetupStatus?

    // Palette colors make the check opaque; the plain symbol cuts it out and the cable shows through it.
    private var stationSymbol: NSImage.SymbolConfiguration { .init(pointSize: metrics.station, weight: .semibold) }

    public init(compact: Bool = false) {
        metrics = compact ? .compact : .regular
        super.init(frame: .zero)
        wantsLayer = true
        for cable in [base, lit] {
            cable.fillColor = nil
            cable.lineWidth = metrics.line
            cable.lineCap = .round
            layer?.addSublayer(cable)
        }
        plug.addSublayer(plugBody)
        plug.addSublayer(plugTip)
        layer?.addSublayer(plug)
        lit.strokeEnd = 0
        lit.shadowOpacity = 0.6
        lit.shadowRadius = metrics.line * 1.5
        lit.shadowOffset = .zero

        mac.image = NSImage(systemSymbolName: "laptopcomputer", accessibilityDescription: "Mac")
        mac.symbolConfiguration = .init(pointSize: metrics.mac, weight: .light)
        phone.image = NSImage(systemSymbolName: "smartphone", accessibilityDescription: tr("Teléfono", "Phone"))
        phone.symbolConfiguration = .init(pointSize: metrics.phone, weight: .light)
        bell.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        phoneName.font = .systemFont(ofSize: 11, weight: .medium)
        phoneName.textColor = .secondaryLabelColor
        phoneName.alignment = .center
        addSubview(mac)
        addSubview(phone)
        if metrics.labels {
            addSubview(bell)
            addSubview(phoneName)
        }

        for step in SetupStatus.bridgeSteps {
            let icon = NSImageView()
            let label = NSTextField(labelWithString: step.title)
            label.font = .systemFont(ofSize: 11, weight: .medium)
            label.alignment = .center
            addSubview(icon)
            if metrics.labels { addSubview(label) }
            stations.append((icon, label))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    public func update(_ status: SetupStatus) {
        self.status = status
        for (step, station) in zip(SetupStatus.bridgeSteps, stations) {
            switch status.state(of: step) {
            case .done:
                station.icon.image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: step.title)
                station.icon.symbolConfiguration = stationSymbol.applying(.init(paletteColors: [.white, .controlAccentColor]))
                station.label.textColor = .labelColor
            case .waiting:
                station.icon.image = NSImage(systemSymbolName: "circle.fill", accessibilityDescription: step.title)
                station.icon.symbolConfiguration = stationSymbol
                station.icon.contentTintColor = .quaternaryLabelColor
                station.label.textColor = .tertiaryLabelColor
            case .failed:
                station.icon.image = NSImage(systemSymbolName: "exclamationmark.circle.fill", accessibilityDescription: step.title)
                station.icon.symbolConfiguration = stationSymbol.applying(.init(paletteColors: [.white, .systemRed]))
                station.label.textColor = .systemRed
            }
        }
        let connected = status.bridgeProgress == 1
        mac.contentTintColor = status.adbFound ? .labelColor : .tertiaryLabelColor
        phone.contentTintColor = connected ? .controlAccentColor : status.phoneName != nil ? .labelColor : .tertiaryLabelColor
        phoneName.stringValue = status.phoneName?.replacingOccurrences(of: "_", with: " ") ?? ""
        switch status.state(of: .notifications) {
        case .done:
            bell.image = NSImage(systemSymbolName: "bell.fill", accessibilityDescription: SetupStep.notifications.title)
            bell.contentTintColor = .controlAccentColor
        case .failed:
            bell.image = NSImage(systemSymbolName: "bell.slash.fill", accessibilityDescription: SetupStep.notifications.title)
            bell.contentTintColor = .systemRed
        case .waiting:
            bell.image = NSImage(systemSymbolName: "bell", accessibilityDescription: SetupStep.notifications.title)
            bell.contentTintColor = .tertiaryLabelColor
        }
        CATransaction.begin()
        CATransaction.setAnimationDuration(0.6)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        applyProgress()
        applyColors()
        CATransaction.commit()
        needsLayout = true
    }

    private var plugged: Bool { status?.bridgeProgress == 1 }

    private func applyProgress() {
        let progress = status?.bridgeProgress ?? 0
        base.strokeEnd = plugged ? 1 : unpluggedShare
        lit.strokeEnd = progress
        plug.setAffineTransform(CGAffineTransform(translationX: plugged ? plugTravel : 0, y: 0))
    }

    override public func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            base.strokeColor = NSColor.quaternaryLabelColor.cgColor
            lit.strokeColor = NSColor.controlAccentColor.cgColor
            lit.shadowColor = NSColor.controlAccentColor.cgColor
            plugBody.fillColor = (plugged ? NSColor.controlAccentColor : NSColor.quaternaryLabelColor).cgColor
            plugTip.fillColor = NSColor.tertiaryLabelColor.cgColor
        }
    }

    override public func layout() {
        super.layout()
        let m = metrics
        let iconY = m.labels ? bounds.midY - 26 : bounds.midY
        let left = CGPoint(x: m.inset, y: iconY)
        let right = CGPoint(x: bounds.width - m.inset, y: iconY)
        place(mac, at: left, size: CGSize(width: m.mac * 1.6, height: m.mac * 1.25))
        place(phone, at: right, size: CGSize(width: m.phone * 1.2, height: m.phone * 1.4))
        place(bell, at: CGPoint(x: left.x + 30, y: left.y + 26), size: CGSize(width: 18, height: 18))
        place(phoneName, at: CGPoint(x: right.x, y: right.y - 40), size: CGSize(width: 120, height: 16))

        let plugHeight = m.line * 3
        let plugLength = plugHeight * 1.8
        plugTravel = plugLength * 1.4
        let start = left.x + m.mac * 0.95
        let pluggedEnd = right.x - m.phone * 0.3 - plugLength
        let unpluggedEnd = pluggedEnd - plugTravel
        unpluggedShare = (unpluggedEnd - start) / (pluggedEnd - start)

        let path = CGMutablePath()
        path.move(to: CGPoint(x: start, y: iconY))
        path.addLine(to: CGPoint(x: pluggedEnd, y: iconY))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.path = path
        lit.path = path
        plug.setAffineTransform(.identity)
        plug.frame = CGRect(x: unpluggedEnd, y: iconY - plugHeight / 2, width: plugLength, height: plugHeight)
        let bodyLength = plugLength * 0.62
        plugBody.path = CGPath(roundedRect: CGRect(x: 0, y: 0, width: bodyLength, height: plugHeight),
                               cornerWidth: plugHeight * 0.3, cornerHeight: plugHeight * 0.3, transform: nil)
        plugTip.path = CGPath(roundedRect: CGRect(x: bodyLength - 1, y: plugHeight * 0.2, width: plugLength - bodyLength + 1, height: plugHeight * 0.6),
                              cornerWidth: plugHeight * 0.2, cornerHeight: plugHeight * 0.2, transform: nil)
        applyProgress()
        CATransaction.commit()

        let count = CGFloat(SetupStatus.bridgeSteps.count + 1)
        for (index, station) in stations.enumerated() {
            let point = CGPoint(x: start + (pluggedEnd - start) * CGFloat(index + 1) / count, y: iconY)
            let side = m.station * 1.35
            place(station.icon, at: point, size: CGSize(width: side, height: side))
            place(station.label, at: CGPoint(x: point.x, y: point.y - 24), size: CGSize(width: 110, height: 16))
        }
    }

    private func place(_ view: NSView, at center: CGPoint, size: CGSize) {
        view.frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}
