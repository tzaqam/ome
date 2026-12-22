import AppKit
import OSLog
import OmeCore

private let log = Logger(subsystem: "dev.ome.Ome", category: "service")

@MainActor
final class ServiceController {
    private let adb: Adb
    private let serverJar: URL
    private let player = AudioPlayer()
    private var session: ReconnectingSession?
    private var clipboard = ClipboardSync()
    private let pasteEchoes = PasteEchoFile.standard
    private var pasteboardChangeCount = NSPasteboard.general.changeCount
    private var pasteboardTimer: Timer?

    private let routes: SoundRoutes
    private let soundOnMac = Holder(true)

    init(adb: Adb, serverJar: URL, routes: SoundRoutes) {
        self.adb = adb
        self.serverJar = serverJar
        self.routes = routes
    }

    func start() {
        guard session == nil else { return }
        let adb = adb
        let jar = serverJar
        let routes = routes
        let soundOnMac = soundOnMac
        let serial = Holder<String?>(nil)
        let session = ReconnectingSession(
            target: .service,
            makeSession: {
                var options = ServerOptions(scid: ServerOptions.randomScid(), displaySize: (0, 0), target: .service)
                options.playsSoundOnMac = routes[serial.value ?? ""].output == .mac
                soundOnMac.value = options.playsSoundOnMac
                return ScrcpySession(adb: adb, serial: serial.value ?? "", options: options, serverJar: jar,
                                     forwardRegistry: .standard)
            },
            deviceIsReady: {
                let found = await adb.pickDevice()?.serial
                serial.value = found
                return found != nil
            },
            displayState: { _ in .unknown }
        )
        self.session = session
        // Audio packets stay off the main thread, so menus or modal alerts never stall playback.
        let ring = player.input
        Task.detached {
            for await event in await session.events {
                if case let .packet(_, _, _, payload) = event { ring.append(payload) }
            }
        }
        Task { [weak self] in
            for await phase in await session.phases {
                log.notice("service \(String(describing: phase), privacy: .public)")
                // A session replaced by soundRouteChanged() can still report its last phases.
                guard self?.session === session else { continue }
                self?.phaseChanged(phase)
            }
        }
        Task { [weak self] in
            for await message in await session.deviceMessages {
                if case let .clipboard(text) = message { self?.phoneClipboardChanged(text) }
            }
        }
        // The Mac has no clipboard change notification; polling changeCount is the standard way. Common modes
        // keep it running while menus track or alerts are up.
        let timer = Timer(timeInterval: 0.3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkPasteboard() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pasteboardTimer = timer
        Task { try? await session.start() }
    }

    private func phaseChanged(_ phase: ReconnectingSession.Phase) {
        let streaming = phase == .streaming
        player.setActive(streaming && soundOnMac.value)
        clipboard.connected = streaming
        if streaming {
            apply(clipboard.reconnected(macText: shareableMacText()))
        }
    }

    private func shareableMacText() -> String? {
        let pasteboard = NSPasteboard.general
        let types = (pasteboard.types ?? []).map(\.rawValue)
        guard ClipboardSync.shouldSync(types: types) else { return nil }
        return pasteboard.string(forType: .string)
    }

    private func checkPasteboard() {
        let pasteboard = NSPasteboard.general
        guard pasteboard.changeCount != pasteboardChangeCount else { return }
        pasteboardChangeCount = pasteboard.changeCount
        guard let text = shareableMacText() else { return }
        apply(clipboard.macChanged(text))
    }

    private func phoneClipboardChanged(_ text: String) {
        if pasteEchoes.consume(text) { clipboard.expectPhoneEcho(text) }
        apply(clipboard.phoneChanged(text))
    }

    private func apply(_ actions: [ClipboardSync.Action]) {
        for action in actions {
            switch action {
            case let .setMac(text):
                let pasteboard = NSPasteboard.general
                pasteboard.clearContents()
                pasteboard.setString(text, forType: .string)
                pasteboardChangeCount = pasteboard.changeCount
            case let .setPhone(text, sequence):
                guard let session else { return }
                Task { await session.send(.setClipboard(sequence: sequence, paste: false, text: text)) }
            }
        }
    }

    /// The capture is chosen when the session starts, so a different route needs a new session.
    func soundRouteChanged(serial: String) async {
        guard session != nil, (routes[serial].output == .mac) != soundOnMac.value else { return }
        await stop()
        start()
    }

    func stop() async {
        pasteboardTimer?.invalidate()
        player.setActive(false)
        await session?.stop()
        session = nil
    }
}

private final class Holder<Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Value
    init(_ value: Value) { _value = value }
    var value: Value {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}
