import Foundation

public enum Language: Sendable {
    case english, spanish

    @TaskLocal public static var current = preferred(from: Locale.preferredLanguages)

    static func preferred(from tags: [String]) -> Language {
        for tag in tags {
            switch tag.split(separator: "-").first {
            case "es": return .spanish
            case "en": return .english
            default: continue
            }
        }
        return .english
    }
}

public func tr(_ spanish: String, _ english: String) -> String {
    Language.current == .spanish ? spanish : english
}
