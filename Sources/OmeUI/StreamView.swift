import AppKit
import AVFoundation
import OmeCore

@MainActor
final class StreamView: NSView, @preconcurrency NSTextInputClient {
    private static let mousePointerId = UInt64.max
    /// Virtual display pixels per window point; keeps text the same size when the window is resized.
    static let displayScale: CGFloat = 1.5

    let displayLayer = AVSampleBufferDisplayLayer()
    var videoSize: CGSize = .zero
    var send: (ControlMessage) -> Void = { _ in }
    var onDropFiles: ([URL]) -> Void = { _ in }
    var onPointerMoved: (NSPoint) -> Void = { _ in }
    var onPointerExited: () -> Void = {}
    var onBack: () -> Void = {}

    private var trackpad = TrackpadScrollMapper()
    private var mousePressed = false
    private var rightPressStart: ContinuousClock.Instant?
    private var pendingRelease: (task: Task<Void, Never>, release: () -> Void)?
    private var markedText = ""
    private var typed = TypedRun()
    private var pasteRestore = PasteRestore()
    private var restoreTask: Task<Void, Never>?
    private let progress = NSProgressIndicator()
    private let videoView = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        displayLayer.videoGravity = .resizeAspect
        displayLayer.isOpaque = true
        layer?.isOpaque = true
        videoView.wantsLayer = true
        videoView.layer?.addSublayer(displayLayer)
        videoView.frame = bounds
        videoView.autoresizingMask = [.width, .height]
        addSubview(videoView)
        progress.style = .spinning
        progress.controlSize = .small
        progress.isDisplayedWhenStopped = false
        progress.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progress)
        NSLayoutConstraint.activate([
            progress.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            progress.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
        ])
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        displayLayer.frame = videoView.bounds
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }

    override func mouseMoved(with event: NSEvent) {
        onPointerMoved(event.locationInWindow)
    }

    override func mouseExited(with event: NSEvent) {
        onPointerExited()
    }

    override var isOpaque: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func setBusy(_ busy: Bool) {
        busy ? progress.startAnimation(nil) : progress.stopAnimation(nil)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) ? .copy : []
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self],
                                                         options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else { return false }
        onDropFiles(urls)
        return true
    }

    func setPlaceholder(_ color: NSColor) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = color.cgColor
        }
    }

    func hideVideo() {
        displayLayer.opacity = 0
    }

    func revealVideo() {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = displayLayer.opacity
        fade.toValue = 1
        fade.duration = 0.2
        displayLayer.opacity = 1
        displayLayer.add(fade, forKey: "reveal")
    }

    private func position(for event: NSEvent) -> Position? {
        CoordinateMapper(viewSize: bounds.size, videoSize: videoSize)
            .position(forViewPoint: convert(event.locationInWindow, from: nil))
    }

    private func touch(_ action: UInt8, _ event: NSEvent, pressure: Float, buttons: UInt32) {
        if action == 0 { finishPendingRelease() }
        let mapper = CoordinateMapper(viewSize: bounds.size, videoSize: videoSize)
        let point = convert(event.locationInWindow, from: nil)
        let p = action == 0 ? mapper.position(forViewPoint: point) : mapper.clampedPosition(forViewPoint: point)
        guard let p, action == 0 || mousePressed else { return }
        mousePressed = action != 1
        send(.injectTouch(action: action, pointerId: Self.mousePointerId, position: p,
                          pressure: pressure, actionButton: 1, buttons: buttons))
    }

    override func mouseDown(with event: NSEvent) {
        typed.reset()
        touch(0, event, pressure: 1, buttons: 1)
    }
    override func mouseDragged(with event: NSEvent) { touch(2, event, pressure: 1, buttons: 1) }
    override func mouseUp(with event: NSEvent) { touch(1, event, pressure: 0, buttons: 0) }

    /// Secondary click is Android's long press, the gesture that opens an item's options there. A quick click is
    /// held down until Android's long-press timeout (500 ms by default) has passed.
    override func rightMouseDown(with event: NSEvent) {
        touch(0, event, pressure: 1, buttons: 1)
        rightPressStart = mousePressed ? ContinuousClock.now : nil
    }
    override func rightMouseDragged(with event: NSEvent) { touch(2, event, pressure: 1, buttons: 1) }
    override func rightMouseUp(with event: NSEvent) {
        guard let start = rightPressStart else { return }
        rightPressStart = nil
        let remaining = Self.longPressHold - (ContinuousClock.now - start)
        guard remaining > .zero else {
            touch(1, event, pressure: 0, buttons: 0)
            return
        }
        let release: () -> Void = { [weak self] in self?.touch(1, event, pressure: 0, buttons: 0) }
        let task = Task { @MainActor [weak self] in
            try? await Task.sleep(for: remaining)
            guard !Task.isCancelled else { return }
            self?.pendingRelease = nil
            release()
        }
        pendingRelease = (task, release)
    }

    private static let longPressHold = Duration.milliseconds(650)

    private func finishPendingRelease() {
        guard let pending = pendingRelease else { return }
        pendingRelease = nil
        pending.task.cancel()
        pending.release()
    }

    override func otherMouseUp(with event: NSEvent) {
        if event.buttonNumber == 3 { onBack() }
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas {
            trackpadScroll(event)
            return
        }
        guard let p = position(for: event) else { return }
        let h = Float(max(-16, min(16, -event.scrollingDeltaX)))
        let v = Float(max(-16, min(16, event.scrollingDeltaY)))
        guard h != 0 || v != 0 else { return }
        send(.injectScroll(position: p, hScroll: h, vScroll: v, buttons: 0))
    }

    private func trackpadScroll(_ event: NSEvent) {
        let phase: TrackpadScrollMapper.Phase
        if !event.momentumPhase.isEmpty {
            phase = .momentum
        } else if event.phase.contains(.began) {
            phase = .began
        } else if event.phase.contains(.ended) || event.phase.contains(.cancelled) {
            phase = .ended
        } else if event.phase.contains(.changed) {
            phase = .changed
        } else {
            return
        }
        let fit = min(bounds.width / max(videoSize.width, 1), bounds.height / max(videoSize.height, 1))
        trackpad.handle(phase, at: position(for: event), deltaX: event.scrollingDeltaX, deltaY: event.scrollingDeltaY,
                        videoScale: fit > 0 ? 1 / fit : 1).forEach(send)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self,
              event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
              let key = event.charactersIgnoringModifiers else { return super.performKeyEquivalent(with: event) }
        let messages = KeyMapper.commandShortcut(key, macClipboard: NSPasteboard.general.string(forType: .string))
        guard !messages.isEmpty else { return super.performKeyEquivalent(with: event) }
        typed.reset()
        messages.forEach(send)
        return true
    }

    override func keyDown(with event: NSEvent) {
        if markedText.isEmpty, let key = KeyMapper.androidKey(macKeyCode: event.keyCode) {
            if key == KeyMapper.deleteKeycode { typed.deleteBackward() } else { typed.reset() }
            send(.injectKeycode(action: 0, keycode: key, repeat: event.isARepeat ? 1 : 0,
                                metaState: KeyMapper.metaState(event.modifierFlags)))
            return
        }
        interpretKeyEvents([event])
    }

    override func keyUp(with event: NSEvent) {
        if markedText.isEmpty, let key = KeyMapper.androidKey(macKeyCode: event.keyCode) {
            send(.injectKeycode(action: 1, keycode: key, repeat: 0, metaState: KeyMapper.metaState(event.modifierFlags)))
        }
    }

    override func doCommand(by selector: Selector) {}

    func insertText(_ string: Any, replacementRange: NSRange) {
        markedText = ""
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        guard !text.isEmpty else { return }
        for _ in 0..<typed.insert(text, replacing: replacementRange) {
            send(.injectKeycode(action: 0, keycode: KeyMapper.deleteKeycode, repeat: 0, metaState: 0))
            send(.injectKeycode(action: 1, keycode: KeyMapper.deleteKeycode, repeat: 0, metaState: 0))
        }
        let previous = pasteRestore.begin(current: NSPasteboard.general.string(forType: .string))
        // Sequence 0: window sessions never read their control socket, so no ack is requested.
        for step in TextInputRouter.steps(for: text, clipboardSequence: 0, restoring: previous) {
            if case let .setClipboard(_, true, pasted) = step.message {
                PasteEchoFile.standard.record(pasted)
            }
            if step.delay == .zero {
                send(step.message)
            } else {
                // One pending restore for a run of quick pastes: the last one brings back the original text.
                restoreTask?.cancel()
                let send = send
                restoreTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(for: step.delay)
                    guard !Task.isCancelled else { return }
                    send(step.message)
                    self?.pasteRestore.finish()
                }
            }
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
    }

    func unmarkText() { markedText = "" }
    func selectedRange() -> NSRange { typed.selectedRange }
    func markedRange() -> NSRange {
        markedText.isEmpty ? NSRange(location: NSNotFound, length: 0)
            : NSRange(location: typed.selectedRange.location, length: markedText.utf16.count)
    }
    func hasMarkedText() -> Bool { !markedText.isEmpty }
    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        NSAttributedString(string: markedText.isEmpty ? typed.substring(range) : markedText)
    }
    func validAttributesForMarkedText() -> [NSAttributedString.Key] { [] }
    func characterIndex(for point: NSPoint) -> Int { NSNotFound }

    /// The press-and-hold accent menu needs a real on-screen anchor; there is no caret, so it sits low in the window.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        let anchor = NSRect(x: bounds.midX, y: bounds.minY + bounds.height * 0.2, width: 1, height: 18)
        return window?.convertToScreen(convert(anchor, to: nil)) ?? .zero
    }
}
