import AppKit
import OmeCore

@MainActor
public final class BridgeView: NSView {
    private struct Metrics {
        let mac: CGFloat, phone: CGFloat, station: CGFloat, line: CGFloat, sag: CGFloat, inset: CGFloat, labels: Bool

        static let regular = Metrics(mac: 46, phone: 40, station: 18, line: 4, sag: 54, inset: 64, labels: true)
        static let compact = Metrics(mac: 22, phone: 20, station: 11, line: 2.5, sag: 14, inset: 22, labels: false)
    }

    private let metrics: Metrics
    private let mac = NSImageView()
    private let phone = NSImageView()
    private let bell = NSImageView()
    private let phoneName = NSTextField(labelWithString: "")
    private let base = CAShapeLayer()
    private let lit = CAShapeLayer()
    private var stations: [(icon: NSImageView, label: NSTextField)] = []
    private var status: SetupStatus?

    // Palette colors make the check opaque; the plain symbol cuts it out and the bridge line shows through it.
    private var stationSymbol: NSImage.SymbolConfiguration { .init(pointSize: metrics.station, weight: .semibold) }

    public init(compact: Bool = false) {
        metrics = compact ? .compact : .regular
        super.init(frame: .zero)
        wantsLayer = true
        for arc in [base, lit] {
            arc.fillColor = nil
            arc.lineWidth = metrics.line
            arc.lineCap = .round
            layer?.addSublayer(arc)
        }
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
        let previous = self.status?.bridgeProgress ?? 0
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
        let progress = status.bridgeProgress
        if progress != previous {
            let grow = CABasicAnimation(keyPath: "strokeEnd")
            grow.fromValue = previous
            grow.toValue = progress
            grow.duration = 0.6
            grow.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            lit.add(grow, forKey: "grow")
        }
        lit.strokeEnd = progress
        applyColors()
        needsLayout = true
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
        }
    }

    /// A circular arc rather than a curve, so equal steps along the angle are equal steps along the line and the
    /// lit stroke ends exactly on a station.
    override public func layout() {
        super.layout()
        let m = metrics
        let iconY = m.labels ? bounds.midY - 26 : bounds.midY - m.sag / 2
        let left = CGPoint(x: m.inset, y: iconY)
        let right = CGPoint(x: bounds.width - m.inset, y: iconY)
        place(mac, at: left, size: CGSize(width: m.mac * 1.6, height: m.mac * 1.25))
        place(phone, at: right, size: CGSize(width: m.phone * 1.2, height: m.phone * 1.4))
        place(bell, at: CGPoint(x: left.x + 30, y: left.y + 26), size: CGSize(width: 18, height: 18))
        place(phoneName, at: CGPoint(x: right.x, y: right.y - 40), size: CGSize(width: 120, height: 16))

        let start = CGPoint(x: left.x + m.mac * 0.95, y: iconY + m.mac * 0.17)
        let end = CGPoint(x: right.x - m.phone * 0.8, y: iconY + m.mac * 0.17)
        let halfChord = (end.x - start.x) / 2
        let radius = (halfChord * halfChord + m.sag * m.sag) / (2 * m.sag)
        let center = CGPoint(x: (start.x + end.x) / 2, y: start.y + m.sag - radius)
        let span = asin(halfChord / radius)
        let path = CGMutablePath()
        path.addArc(center: center, radius: radius, startAngle: .pi / 2 + span, endAngle: .pi / 2 - span, clockwise: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.path = path
        lit.path = path
        CATransaction.commit()

        let count = CGFloat(SetupStatus.bridgeSteps.count + 1)
        for (index, station) in stations.enumerated() {
            let angle = .pi / 2 + span - 2 * span * CGFloat(index + 1) / count
            let point = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            let side = m.station * 1.35
            place(station.icon, at: point, size: CGSize(width: side, height: side))
            place(station.label, at: CGPoint(x: point.x, y: point.y - 24), size: CGSize(width: 110, height: 16))
        }
    }

    private func place(_ view: NSView, at center: CGPoint, size: CGSize) {
        view.frame = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height)
    }
}
