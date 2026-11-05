import AppKit
import OSLog
import OmeCore

private let log = Logger(subsystem: "dev.ome.Ome", category: "lag")

@MainActor
final class LagReporter {
    private let app: String
    private let frames = FrameLog()
    private var help: PhoneHelp?
    private var lastLag: TimeInterval?
    private var lastSample: TimeInterval?
    private var culprit: LagCulprit?
    private var reported: LagCulprit?
    private var ticker: Task<Void, Never>?

    init(app: String) {
        self.app = app
    }

    /// Safe from the video thread.
    nonisolated func frameArrived(pts: UInt64) { frames.frameArrived(pts: pts) }

    func start(help: PhoneHelp?) {
        self.help = help
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await self?.tick()
            }
        }
    }

    func stop() {
        ticker?.cancel()
        report(nil)
    }

    private func tick() async {
        let now = ProcessInfo.processInfo.systemUptime
        if frames.isLagging(at: now) {
            lastLag = now
            if lastSample.map({ now - $0 > 10 }) ?? true {
                lastSample = now
                let load = await help?.load()
                culprit = LagCulprit.culprit(phoneBusy: load?.busy, thermal: load?.thermal,
                                             macThermal: ProcessInfo.processInfo.thermalState)
                log.notice("lag \(String(describing: self.culprit), privacy: .public) busy \(load?.busy ?? -1) thermal \(load?.thermal ?? -1)")
            }
            report(culprit ?? .connection)
        } else if let lastLag, now - lastLag > 3 {
            self.lastLag = nil
            lastSample = nil
            report(nil)
        }
    }

    private func report(_ culprit: LagCulprit?) {
        guard culprit != reported, let id = Bundle.main.bundleIdentifier else { return }
        reported = culprit
        var info = ["app": app]
        info["culprit"] = culprit?.rawValue
        DistributedNotificationCenter.default().postNotificationName(Brand.lag, object: id, userInfo: info,
                                                                     deliverImmediately: true)
    }
}

private final class FrameLog: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor = LagMonitor()

    func frameArrived(pts: UInt64) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.withLock { monitor.frameArrived(pts: pts, at: now) }
    }

    func isLagging(at now: TimeInterval) -> Bool {
        lock.withLock { monitor.isLagging(at: now) }
    }
}
