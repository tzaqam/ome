import AppKit
import OmeCore

@MainActor
final class VolumeItem: NSObject {
    let item = NSMenuItem()
    var onChange: (Int) -> Void = { _ in }
    private let icon = NSImageView()
    private let slider = NSSlider(value: 0, minValue: 0, maxValue: 15, target: nil, action: nil)

    override init() {
        super.init()
        slider.target = self
        slider.action = #selector(moved)
        slider.isContinuous = true
        slider.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.contentTintColor = .secondaryLabelColor
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        row.addSubview(icon)
        row.addSubview(slider)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            slider.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            slider.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            slider.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        item.view = row
        item.isHidden = true
        updateIcon()
    }

    func show(level: Int, max: Int) {
        item.isHidden = false
        slider.maxValue = Double(max)
        slider.integerValue = level
        updateIcon()
    }

    func hide() {
        item.isHidden = true
    }

    @objc private func moved() {
        updateIcon()
        onChange(slider.integerValue)
    }

    private func updateIcon() {
        let fraction = slider.maxValue > 0 ? slider.doubleValue / slider.maxValue : 0
        let name = fraction == 0 ? "speaker.slash.fill" : fraction < 0.34 ? "speaker.wave.1.fill"
            : fraction < 0.67 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
        icon.image = NSImage(systemSymbolName: name, accessibilityDescription: tr("Volumen", "Volume"))
    }
}
