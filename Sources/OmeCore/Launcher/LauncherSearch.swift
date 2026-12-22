import Foundation

public enum LauncherSearch {
    public static func filter(_ apps: [AndroidApp], query: String) -> [AndroidApp] {
        let needle = fold(query.trimmingCharacters(in: .whitespaces))
        let byName = apps.sorted { lhs, rhs in
            if lhs.isSystem != rhs.isSystem { return !lhs.isSystem }
            return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
        }
        guard !needle.isEmpty else { return byName }
        func rank(_ app: AndroidApp) -> Int? {
            let name = fold(app.name)
            if name.hasPrefix(needle) { return 0 }
            if name.contains(needle) { return 1 }
            if fold(app.package).contains(needle) { return 2 }
            return nil
        }
        return byName.compactMap { app in rank(app).map { (app, $0) } }
            .enumerated()
            .sorted { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }
            .map(\.element.0)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
