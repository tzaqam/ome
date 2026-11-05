import Foundation

public enum DisplayProbe {
    /// "[server] INFO: New display: 1920x1080/160 (id=43)" → 43
    public static func displayId(fromLogLine line: String) -> Int? {
        guard line.contains("New display:"), let open = line.range(of: "(id="),
              let close = line[open.upperBound...].firstIndex(of: ")") else { return nil }
        return Int(line[open.upperBound..<close])
    }

    /// Reads `dumpsys activity activities`: true when the "Display #<id>" section has a task activity
    /// ("* Hist #N") of `package` and the top task is not a home one. Going back from the app's first screen leaves
    /// Samsung's secondary-display launcher there; on Android 13 the app's task stays listed behind it, so being listed
    /// is not enough. Other lines mention ActivityRecord too (resumed summaries, global state after the last
    /// section), so only Hist entries count, and any unindented line closes the section. Android 13 pads the entry
    /// number ("* Hist  #0"), so spacing is not fixed.
    public static func hasApp(_ package: String, onDisplay id: Int, dumpsys: String) -> Bool {
        let header = "Display #\(id) "
        var inSection = false
        var topIsHome: Bool?
        var listed = false
        for line in dumpsys.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.first.map({ !$0.isWhitespace }) ?? false {
                inSection = line.hasPrefix(header)
                continue
            }
            guard inSection else { continue }
            if topIsHome == nil, line.contains("type=") {
                topIsHome = line.contains("type=home")
            }
            if isHistEntry(line.trimmingCharacters(in: .whitespaces)), line.contains(" \(package)/") {
                listed = true
            }
        }
        return listed && topIsHome != true
    }

    /// Another app's task on top of a window's display, started from the window's app as a task of its own (an
    /// APK opened after installing, a link sent to a browser). Activities another app shows inside the window's own
    /// task (pickers, in-app browsers, a camera capture) are part of that task and never count.
    public struct Guest: Equatable, Sendable {
        public let rootTaskId: Int
        public let package: String
    }

    public struct State: Equatable, Sendable {
        public let hasApp: Bool
        public let guest: Guest?

        public static let unknown = State(hasApp: true, guest: nil)
    }

    public static func state(of package: String, onDisplay id: Int, dumpsys: String) -> State {
        State(hasApp: hasApp(package, onDisplay: id, dumpsys: dumpsys),
              guest: guest(onDisplay: id, owner: package, dumpsys: dumpsys))
    }

    /// The top root task's bottom Hist entry is the activity its task started from, so its package owns the task.
    /// Android 12 opens a root task with "RootTask #N: type=…" and repeats it as "* Task{… #N …}"; Android 13 only
    /// has the Task line, and nested tasks carry "rootTaskId=".
    static func guest(onDisplay id: Int, owner: String, dumpsys: String) -> Guest? {
        let header = "Display #\(id) "
        var inSection = false
        var rootTaskId: Int?
        var standard = false
        var root: String?
        func number(after marker: Character, in text: String) -> Int? {
            Int(text.drop { $0 != marker }.dropFirst().prefix { $0.isNumber })
        }
        scan: for line in dumpsys.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.first.map({ !$0.isWhitespace }) ?? false {
                if inSection { break }
                inSection = line.hasPrefix(header)
                continue
            }
            guard inSection else { continue }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let opensRoot = trimmed.hasPrefix("RootTask #") || trimmed.hasPrefix("Stack #")
                || (trimmed.hasPrefix("* Task{") && !trimmed.contains("rootTaskId="))
            if opensRoot {
                let taskId = number(after: "#", in: trimmed)
                switch rootTaskId {
                case nil:
                    rootTaskId = taskId
                    standard = trimmed.contains("type=standard")
                case taskId:
                    continue
                default:
                    break scan
                }
            } else if rootTaskId != nil, isHistEntry(trimmed), let record = trimmed.range(of: "ActivityRecord{") {
                let fields = trimmed[record.upperBound...].split(separator: " ")
                if fields.count > 2 { root = String(fields[2].prefix { $0 != "/" }) }
            }
        }
        guard let rootTaskId, standard, let root, root != owner else { return nil }
        return Guest(rootTaskId: rootTaskId, package: root)
    }

    private static func isHistEntry(_ line: String) -> Bool {
        guard line.hasPrefix("* Hist") else { return false }
        return line.dropFirst("* Hist".count).drop(while: { $0 == " " }).first == "#"
    }
}
