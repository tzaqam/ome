import AppKit
import OmeCore

@MainActor
final class SoundItem: NSObject {
    let item = NSMenuItem()
    var onChange: (SoundOutput) -> Void = { _ in }
    private let picker = NSSegmentedControl(labels: ["Mac", tr("Teléfono", "Phone")], trackingMode: .selectOne,
                                            target: nil, action: nil)

    override init() {
        super.init()
        picker.target = self
        picker.action = #selector(picked)
        picker.segmentDistribution = .fillEqually
        picker.translatesAutoresizingMaskIntoConstraints = false
        let icon = NSImageView(image: NSImage(systemSymbolName: "hifispeaker.fill",
                                              accessibilityDescription: tr("Sonido", "Sound")) ?? NSImage())
        icon.contentTintColor = .secondaryLabelColor
        icon.translatesAutoresizingMaskIntoConstraints = false
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 30))
        row.addSubview(icon)
        row.addSubview(picker)
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 14),
            icon.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            picker.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            picker.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -14),
            picker.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
        item.view = row
        item.isHidden = true
    }

    func show(_ output: SoundOutput) {
        item.isHidden = false
        picker.selectedSegment = output == .mac ? 0 : 1
    }

    func hide() {
        item.isHidden = true
    }

    @objc private func picked() {
        onChange(picker.selectedSegment == 0 ? .mac : .phone)
    }
}
