import AppKit
import OmeCore

@MainActor
public final class AppWindowController: NSWindowController, NSWindowDelegate, NSMenuItemValidation {
    private let session: any StreamSession
    private let streamView: StreamView
    private let renderer: VideoRenderer
    private var debouncer: ResizeDebouncer?
    private var tasks: [Task<Void, Never>] = []
    private var terminatorId: UUID?
    private var titlebar: TitlebarSampler?
    private let input: OrderedSender<ControlMessage>
    private var hidesTitlebar = UserDefaults.standard.bool(forKey: "hidesTitlebar")
    private var hideButtons: Task<Void, Never>?
    private var showButtons: Task<Void, Never>?
    private let help: PhoneHelp?
    private let notice = ConnectionStatusView()
    private let lag: LagReporter
    private let proportions: NSSize?

    public init(session: any StreamSession, title: String, contentSize: NSSize, resizesDisplay: Bool = true,
                keepsProportions: Bool = false, uploader: FileDropUploader? = nil, help: PhoneHelp? = nil) {
        self.session = session
        self.help = help
        proportions = keepsProportions ? contentSize : nil
        lag = LagReporter(app: title)
        input = OrderedSender { message in await session.send(message) }
        streamView = StreamView(frame: NSRect(origin: .zero, size: contentSize))
        // Android's own open animation (the app zooming in on its display) would play inside the window; the video
        // stays hidden until it is over (see LaunchReveal) and then fades in over the app's color.
        renderer = VideoRenderer(layer: .init(streamView.displayLayer), onVideoSizeChange: { [weak streamView] size in
            Task { @MainActor in streamView?.videoSize = size }
        }, onReady: { [weak streamView] in
            Task { @MainActor in streamView?.revealVideo() }
        })
        streamView.hideVideo()
        notice.hide()
        notice.translatesAutoresizingMaskIntoConstraints = false
        streamView.addSubview(notice)
        NSLayoutConstraint.activate([
            notice.centerXAnchor.constraint(equalTo: streamView.centerXAnchor),
            notice.centerYAnchor.constraint(equalTo: streamView.centerYAnchor),
        ])

        let window = NSWindow(contentRect: NSRect(origin: .zero, size: contentSize),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = title
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        // Full screen would stretch a locked app across the screen, where Android letterboxes it.
        window.collectionBehavior.insert(keepsProportions ? .fullScreenNone : .fullScreenPrimary)
        window.contentView = streamView
        window.center()
        super.init(window: window)
        // Set through the controller: a window controller clears the window's own autosave name when it takes it.
        // Each shim is its own Mac app with its own defaults, so one fixed name keeps one frame per Android app.
        shouldCascadeWindows = false
        windowFrameAutosaveName = "Window"
        if !resizesDisplay {
            let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            window.setContentSize(contentSize)
            window.setFrameTopLeftPoint(topLeft)
        } else if let proportions {
            // A frame saved before the app's shape was known can be off; its height is kept.
            window.contentAspectRatio = proportions
            let topLeft = NSPoint(x: window.frame.minX, y: window.frame.maxY)
            let height = window.contentRect(forFrameRect: window.frame).height
            window.setContentSize(NSSize(width: height * proportions.width / proportions.height, height: height))
            window.setFrameTopLeftPoint(topLeft)
        }
        window.delegate = self
        titlebar = TitlebarSampler(layer: streamView.displayLayer, window: window)
        let placeholder = titlebar?.initialColor ?? .windowBackgroundColor
        window.backgroundColor = placeholder
        streamView.setPlaceholder(placeholder)

        let session = session
        streamView.send = { [input] message in input.send(message) }
        streamView.onPointerMoved = { [weak self] point in self?.pointerMoved(to: point) }
        streamView.onPointerExited = { [weak self] in self?.pointerExited() }
        streamView.onBack = { [weak self] in self?.goBack(nil) }
        if let uploader {
            streamView.onDropFiles = { [weak streamView] urls in
                streamView?.setBusy(true)
                Task { @MainActor in
                    await uploader.upload(urls)
                    streamView?.setBusy(false)
                }
            }
        }
        if resizesDisplay {
            debouncer = ResizeDebouncer { width, height in
                Task { await session.send(.resizeDisplay(width: width, height: height)) }
            }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @objc public func goBack(_ sender: Any?) {
        input.send(.backOrScreenOn(action: 0))
        input.send(.backOrScreenOn(action: 1))
    }

    private func addBackButton() {
        guard let window, let zoom = window.standardWindowButton(.zoomButton), let bar = zoom.superview else { return }
        let button = NSButton(image: NSImage(systemSymbolName: "chevron.backward", accessibilityDescription: tr("Atrás", "Back"))!,
                              target: self, action: #selector(goBack(_:)))
        button.isBordered = false
        button.symbolConfiguration = .init(pointSize: 12, weight: .semibold)
        button.contentTintColor = .secondaryLabelColor
        button.frame = NSRect(x: zoom.frame.maxX + 12, y: zoom.frame.midY - 10, width: 20, height: 20)
        button.autoresizingMask = [.maxXMargin, .minYMargin]
        bar.addSubview(button)
    }

    /// Hidden outright, not just made clear, so clicks along the top reach the app.
    @objc public func toggleTitlebar(_ sender: Any?) {
        hidesTitlebar.toggle()
        UserDefaults.standard.set(hidesTitlebar, forKey: "hidesTitlebar")
        applyTitlebarMode()
    }

    public func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(toggleTitlebar(_:)) { item.state = hidesTitlebar ? .on : .off }
        return true
    }

    private var titlebarContainer: NSView? {
        window?.standardWindowButton(.closeButton)?.superview?.superview
    }

    private var overlaysTitlebar: Bool {
        guard let window else { return false }
        return hidesTitlebar && !window.styleMask.contains(.fullScreen)
    }

    private func applyTitlebarMode() {
        guard let window else { return }
        if overlaysTitlebar {
            window.styleMask.insert(.fullSizeContentView)
        } else if !window.styleMask.contains(.fullScreen) {
            window.styleMask.remove(.fullSizeContentView)
        }
        hideButtons?.cancel()
        hideButtons = nil
        showButtons?.cancel()
        showButtons = nil
        setTitlebarShown(!overlaysTitlebar)
        titlebarContainer?.alphaValue = overlaysTitlebar ? 0 : 1
        window.contentView?.layoutSubtreeIfNeeded()
        debouncer?.windowDidResize(to: streamView.bounds.size, backingScale: StreamView.displayScale)
    }

    private func setTitlebarShown(_ shown: Bool) {
        guard let window else { return }
        titlebarContainer?.isHidden = !shown
        let overlay = shown && overlaysTitlebar
        window.titlebarAppearsTransparent = !overlay
        window.titleVisibility = overlay ? .visible : .hidden
    }

    private func pointerMoved(to point: NSPoint) {
        guard overlaysTitlebar, let container = titlebarContainer else { return }
        if isOnTopEdge(point) {
            hideButtons?.cancel()
            hideButtons = nil
            guard container.isHidden, showButtons == nil else { return }
            showButtons = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                guard !Task.isCancelled, let self, let container = self.titlebarContainer else { return }
                self.showButtons = nil
                self.setTitlebarShown(true)
                await NSAnimationContext.runAnimationGroup { $0.duration = 0.2; container.animator().alphaValue = 1 }
            }
        } else {
            showButtons?.cancel()
            showButtons = nil
            hideTitlebarSoon(after: .seconds(1))
        }
    }

    private func isOnTopEdge(_ point: NSPoint) -> Bool {
        guard let window else { return false }
        let strip = max(window.frame.height - window.contentLayoutRect.height, 28)
        return point.x >= 0 && point.x <= window.frame.width
            && point.y > window.frame.height - strip && point.y <= window.frame.height
    }

    private func pointerExited() {
        guard overlaysTitlebar else { return }
        showButtons?.cancel()
        showButtons = nil
        hideTitlebarSoon(after: .milliseconds(600))
    }

    private func hideTitlebarSoon(after delay: Duration) {
        guard let container = titlebarContainer, !container.isHidden, hideButtons == nil else { return }
        hideButtons = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self, let container = self.titlebarContainer else { return }
            // The bar showing over the video sends the view a stray exit, and a resting pointer sends no moves to
            // correct it; where the pointer actually is decides.
            if let window = self.window, self.isOnTopEdge(window.mouseLocationOutsideOfEventStream) {
                self.hideButtons = nil
                return
            }
            await NSAnimationContext.runAnimationGroup { $0.duration = 0.3; container.animator().alphaValue = 0 }
            guard !Task.isCancelled else { return }
            if self.overlaysTitlebar { self.setTitlebarShown(false) }
            self.hideButtons = nil
        }
    }

    public func windowDidEnterFullScreen(_ notification: Notification) {
        applyTitlebarMode()
    }

    public func windowDidExitFullScreen(_ notification: Notification) {
        applyTitlebarMode()
    }

    public func start() {
        let session = session
        terminatorId = SessionTerminator.shared.register { await session.stop() }
        applyTitlebarMode()
        showWindow(nil)
        addBackButton()
        titlebar?.start()
        window?.makeFirstResponder(streamView)
        let renderer = renderer
        let lag = lag
        lag.start(help: help)
        tasks.append(Task.detached { [session] in
            for await event in await session.events {
                if case let .packet(pts, false, _, _) = event { lag.frameArrived(pts: pts) }
                await renderer.handle(event)
            }
        })
        tasks.append(Task { [weak self, session] in
            for await state in await session.stateChanges {
                if case .ended = state {
                    await self?.renderer.showDisconnected()
                    self?.showNotice(phone: .missing, tr("Desconectado", "Disconnected"))
                }
            }
        })
        if let reconnecting = session as? ReconnectingSession {
            // "Back" from the app's first screen leaves it for the wallpaper until it is brought back; the window
            // keeps the app's color over that moment, so going back there simply does nothing.
            tasks.append(Task { [weak self, renderer] in
                for await _ in await reconnecting.backReturns {
                    guard let streamView = self?.streamView else { return }
                    streamView.hideVideo()
                    await renderer.revealWhenSettled { [weak streamView] in
                        Task { @MainActor in streamView?.revealVideo() }
                    }
                }
            })
            tasks.append(Task { [weak self] in
                for await phase in await reconnecting.phases {
                    switch phase {
                    case .waitingForDevice:
                        await self?.renderer.showDisconnected()
                        switch await self?.help?.state() ?? .missing {
                        case .missing: self?.showNotice(phone: .missing, tr("Conecta el teléfono", "Connect the phone"))
                        case .unauthorized: self?.showNotice(phone: .unauthorized, tr("Acepta en el teléfono", "Accept on the phone"))
                        // Still there: the stream dropped on its own and the session is already reconnecting.
                        case .ready: break
                        }
                    case .failedToStart:
                        self?.showNotice(phone: .ready(""), tr("No se pudo abrir", "Couldn't open"))
                    case .appMissing:
                        await self?.renderer.showDisconnected()
                        self?.showNotice(phone: .ready(""), tr("No está en este teléfono", "Not on this phone"))
                    case .streaming:
                        self?.notice.hide()
                    case .connecting:
                        break
                    }
                }
            })
            tasks.append(Task { [weak self] in
                for await _ in await reconnecting.inputBlocked {
                    guard let help = self?.help else { continue }
                    let hint = await help.inputBlockedHint()
                    self?.showNotice(phone: .ready(""), hint, linked: true,
                                     action: .init(title: tr("Abrir opciones", "Open Options")) { [weak self] in
                                         self?.notice.hide()
                                         Task { await help.openDeveloperSettings() }
                                     })
                }
            })
        }
        Task { [weak self, session] in
            do {
                try await session.start()
            } catch {
                self?.showNotice(phone: .ready(""), tr("No se pudo abrir", "Couldn't open"))
            }
        }
    }

    private func showNotice(phone: PhoneState, _ message: String, linked: Bool = false,
                            action: ConnectionStatusView.Action? = nil) {
        let status = SetupStatus(adbFound: true, phone: phone, companion: linked ? .linked : .waiting, macNotifications: true)
        notice.show(status: status, message: message, action: action)
    }

    /// The green button's zoom fills the screen otherwise, past a locked app's proportions.
    public func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        guard let proportions else { return newFrame }
        let room = window.contentRect(forFrameRect: newFrame).size
        let scale = min(room.width / proportions.width, room.height / proportions.height)
        var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(
            width: proportions.width * scale, height: proportions.height * scale)))
        frame.origin = NSPoint(x: newFrame.midX - frame.width / 2, y: newFrame.maxY - frame.height)
        return frame
    }

    public func windowDidResize(_ notification: Notification) {
        debouncer?.windowDidResize(to: streamView.bounds.size, backingScale: StreamView.displayScale)
    }

    public func windowWillClose(_ notification: Notification) {
        tasks.forEach { $0.cancel() }
        lag.stop()
        titlebar?.stop()
        input.finish()
        if let terminatorId { SessionTerminator.shared.stopNow(terminatorId) }
    }
}
