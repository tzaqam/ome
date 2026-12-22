import Testing
@testable import OmeCore

@Suite struct LanguageTests {
    @Test func firstSupportedLanguageOfTheMacWins() {
        #expect(Language.preferred(from: ["es-MX", "en-US"]) == .spanish)
        #expect(Language.preferred(from: ["en-MX", "es-MX"]) == .english)
        #expect(Language.preferred(from: ["fr-FR", "es-ES"]) == .spanish)
    }

    @Test func anyOtherLanguageGetsEnglish() {
        #expect(Language.preferred(from: ["de-DE", "fr-FR"]) == .english)
        #expect(Language.preferred(from: []) == .english)
    }

    @Test func lookalikeLanguageIsNotSpanish() {
        #expect(Language.preferred(from: ["est-EE"]) == .english)
    }

    @Test func textFollowsTheLanguage() {
        Language.$current.withValue(.english) {
            #expect(AppAction.forceStop.title == "Force Stop")
            #expect(LagCulprit.connection.message(for: "BBVA") == "BBVA is slow because of the connection")
            #expect(SetupGuide.page(for: SetupStatus(adbFound: false, phone: .missing, companion: .waiting,
                                                     macNotifications: nil)).title == "Install adb")
            #expect(ShimSpec.phoneScreen.displayName == "Phone")
            #expect(ShimSpec.files.displayName == "Files")
        }
        Language.$current.withValue(.spanish) {
            #expect(AppAction.forceStop.title == "Forzar cierre")
            #expect(ShimSpec.phoneScreen.displayName == "Teléfono")
        }
    }
}

/// Runs a suite in Spanish, so tests that name a text do not depend on the language of the Mac running them.
struct InSpanish: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(for test: Test, testCase: Test.Case?,
                      performing function: @Sendable () async throws -> Void) async throws {
        try await Language.$current.withValue(.spanish, operation: function)
    }
}

extension Trait where Self == InSpanish {
    static var inSpanish: InSpanish { InSpanish() }
}
