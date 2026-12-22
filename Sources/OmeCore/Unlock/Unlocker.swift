import Foundation

public enum UnlockResult: Equatable, Sendable {
    case notLocked
    case dismissedSwipe
    case unlocked
    case stillLocked
    case needsPin
    case alreadyTried
}

/// A PIN is tried at most once per connection: Android locks the phone out after several wrong PINs.
public final class Unlocker: @unchecked Sendable {
    private let adb: Adb
    private let lock = NSLock()
    private var tried: Set<String> = []

    public init(adb: Adb) {
        self.adb = adb
    }

    public static func isLocked(windowDump: String) -> Bool {
        windowDump.contains("isKeyguardShowing=true") || windowDump.contains("mShowingLockscreen=true")
    }

    /// KeyguardServiceDelegate reports `secure=true` when a PIN, pattern or password protects the lock screen.
    public static func needsPin(windowDump: String) -> Bool {
        isLocked(windowDump: windowDump) && windowDump.contains("secure=true")
    }

    public func connectionEnded(serial: String) {
        _ = lock.withLock { tried.remove(serial) }
    }

    public func unlockOnce(serial: String, pin: String?) async -> UnlockResult {
        guard !lock.withLock({ tried.contains(serial) }) else { return .alreadyTried }
        guard let dump = try? await adb.shell(serial: serial, ["dumpsys", "window"]) else { return .notLocked }
        guard Self.isLocked(windowDump: dump.stdout) else { return .notLocked }
        let wake = [["input", "keyevent", "224"], ["input", "keyevent", "82"]]
        guard Self.needsPin(windowDump: dump.stdout) else {
            for command in wake { _ = try? await adb.shell(serial: serial, command) }
            return .dismissedSwipe
        }
        guard let pin else { return .needsPin }
        guard lock.withLock({ tried.insert(serial).inserted }) else { return .alreadyTried }
        for command in wake + [["input", "text", pin], ["input", "keyevent", "66"]] {
            _ = try? await adb.shell(serial: serial, command)
        }
        guard let after = try? await adb.shell(serial: serial, ["dumpsys", "window"]) else { return .stillLocked }
        return Self.isLocked(windowDump: after.stdout) ? .stillLocked : .unlocked
    }
}
