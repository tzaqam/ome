import AppKit

public enum KeyMapper {
    public static let deleteKeycode: Int32 = 67

    private static let keys: [UInt16: Int32] = [
        36: 66,   // Return → ENTER
        76: 66,   // keypad Enter → ENTER
        51: 67,   // Delete → DEL
        117: 112, // Forward Delete → FORWARD_DEL
        48: 61,   // Tab
        53: 111,  // Escape
        123: 21,  // ←
        124: 22,  // →
        125: 20,  // ↓
        126: 19,  // ↑
        115: 122, // Home → MOVE_HOME
        119: 123, // End → MOVE_END
        116: 92,  // Page Up
        121: 93,  // Page Down
    ]

    public static func androidKey(macKeyCode: UInt16) -> Int32? {
        keys[macKeyCode]
    }

    /// Paste sends the Mac text itself, so it works before the clipboard sync catches up.
    public static func commandShortcut(_ key: String, macClipboard: String?) -> [ControlMessage] {
        func tap(_ keycode: Int32, meta: Int32 = 0) -> [ControlMessage] {
            [.injectKeycode(action: 0, keycode: keycode, repeat: 0, metaState: meta),
             .injectKeycode(action: 1, keycode: keycode, repeat: 0, metaState: meta)]
        }
        switch key.lowercased() {
        case "v": return macClipboard.map { [.setClipboard(sequence: 0, paste: true, text: $0)] } ?? []
        case "c": return tap(278)          // KEYCODE_COPY
        case "x": return tap(277)          // KEYCODE_CUT
        case "a": return tap(29, meta: 0x3000) // Ctrl+A
        default: return []
        }
    }

    /// Command is intentionally not forwarded: its shortcuts belong to the Mac app.
    public static func metaState(_ flags: NSEvent.ModifierFlags) -> Int32 {
        var meta: Int32 = 0
        if flags.contains(.shift) { meta |= 0x41 }
        if flags.contains(.control) { meta |= 0x3000 }
        if flags.contains(.option) { meta |= 0x12 }
        return meta
    }
}
