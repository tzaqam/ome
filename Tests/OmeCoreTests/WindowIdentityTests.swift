import Testing
@testable import OmeCore

@Suite struct NightModeSyncTests {
    @Test func commandFollowsMac() {
        #expect(NightModeSync.command(dark: true) == ["cmd", "uimode", "night", "yes"])
        #expect(NightModeSync.command(dark: false) == ["cmd", "uimode", "night", "no"])
    }

    @Test func appliesOncePerPhoneAndAppearance() {
        var sync = NightModeSync()
        let answers = [("A", true), ("A", true), ("A", false), ("B", false)].map { sync.needsApply(serial: $0.0, dark: $0.1) }
        #expect(answers == [true, false, true, true])
    }

    @Test func failedApplyIsRetried() {
        var sync = NightModeSync()
        let first = sync.needsApply(serial: "A", dark: true)
        sync.failed()
        let retry = sync.needsApply(serial: "A", dark: true)
        #expect(first && retry)
    }
}

@Suite struct TitlebarTintTests {
    @Test func firstColorIsTaken() {
        var tint = TitlebarTint()
        let taken = tint.update(RGB(red: 0.1, green: 0.5, blue: 0.3))
        #expect(taken == RGB(red: 0.1, green: 0.5, blue: 0.3))
    }

    @Test func tinyChangesAreIgnored() {
        var tint = TitlebarTint()
        _ = tint.update(RGB(red: 0.5, green: 0.5, blue: 0.5))
        let noise = tint.update(RGB(red: 0.51, green: 0.5, blue: 0.49))
        let change = tint.update(RGB(red: 0.1, green: 0.5, blue: 0.5))
        #expect(noise == nil)
        #expect(change == RGB(red: 0.1, green: 0.5, blue: 0.5))
    }

    @Test func darknessUsesLuminance() {
        #expect(RGB(red: 0.07, green: 0.07, blue: 0.1).isDark)
        #expect(!RGB(red: 1, green: 1, blue: 1).isDark)
        #expect(RGB(red: 0.0, green: 0.0, blue: 1.0).isDark)
        #expect(!RGB(red: 1.0, green: 0.85, blue: 0.0).isDark)
    }
}

@Suite struct TopEdgeTests {
    private let teal = RGB(red: 0.0, green: 0.5, blue: 0.5)

    @Test func solidBarGivesItsColor() {
        let row = Array(repeating: teal, count: 64)
        #expect(TopEdge.uniformColor(row) == teal)
    }

    @Test func iconsOnABarStillCount() {
        var row = Array(repeating: teal, count: 64)
        row[3] = RGB(red: 1, green: 1, blue: 1)
        row[60] = RGB(red: 0, green: 0, blue: 0)
        let color = TopEdge.uniformColor(row)
        #expect(color != nil)
    }

    @Test func photoIsNotABar() {
        let row = (0..<64).map { RGB(red: Double($0) / 63, green: 0.3, blue: 1 - Double($0) / 63) }
        #expect(TopEdge.uniformColor(row) == nil)
    }

    @Test func mixGoesBetween() {
        let mid = RGB(red: 0, green: 0, blue: 0).mixed(with: RGB(red: 1, green: 0.5, blue: 0), by: 0.5)
        #expect(mid == RGB(red: 0.5, green: 0.25, blue: 0))
    }
}

@Suite struct TitlebarPaletteTests {
    private let white = RGB(red: 1, green: 1, blue: 1)
    private let gray = RGB(red: 0.95, green: 0.94, blue: 0.93)
    private let black = RGB(red: 0, green: 0, blue: 0)
    private let teal = RGB(red: 0, green: 0.5, blue: 0.5)

    @Test func barKeepsTheMostSeenColor() {
        var palette = TitlebarPalette(stored: nil)
        let shown = [white, white, white, black, black, nil].map { palette.observe($0) }
        #expect(shown == [white, white, white, white, white, white])
        #expect(palette.dominant == white)
    }

    @Test func photosAndLetterboxesDoNotChangeTheBar() {
        var palette = TitlebarPalette(stored: gray)
        let shown = [nil, black, RGB(red: 0.2, green: 0.6, blue: 0.1), nil].map { palette.observe($0) }
        #expect(shown == [gray, gray, gray, gray])
    }

    @Test func dialogDimmingIsFollowedButNotLearned() {
        var palette = TitlebarPalette(stored: white)
        let dimmed = RGB(red: 0.4, green: 0.4, blue: 0.4)
        var shown: [RGB?] = []
        for _ in 0..<100 { shown.append(palette.observe(dimmed)) }
        shown.append(palette.observe(white))
        #expect(shown.first == dimmed)
        #expect(shown.last == white)
        #expect(palette.dominant == white)
    }

    @Test func tintedBarsDimByTheSameFactor() {
        var palette = TitlebarPalette(stored: teal)
        let dimmedTeal = palette.observe(RGB(red: 0, green: 0.2, blue: 0.2))
        let otherColor = palette.observe(RGB(red: 0.5, green: 0.2, blue: 0.2))
        #expect(dimmedTeal == RGB(red: 0, green: 0.2, blue: 0.2))
        #expect(otherColor == teal)
    }

    @Test func storedColorNeedsAWhileToBeReplaced() {
        var palette = TitlebarPalette(stored: gray)
        for _ in 0..<10 { _ = palette.observe(teal) }
        #expect(palette.dominant == gray)
        for _ in 0..<40 { _ = palette.observe(teal) }
        #expect(palette.dominant == teal)
    }
}

@Suite struct RGBHexTests {
    @Test func roundTrips() {
        #expect(RGB(red: 1, green: 0.5, blue: 0).hex == "FF8000")
        #expect(RGB(hex: "FF8000")?.hex == "FF8000")
        #expect(RGB(hex: "nope") == nil)
    }
}
