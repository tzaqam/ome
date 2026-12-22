import Testing
@testable import OmeCore

@Suite struct AppShapeTests {
    @Test(arguments: [1, 7, 9, 12])
    func portraitOrientationsLockPortrait(_ orientation: Int) {
        #expect(AppShape(orientation: orientation) == .portrait)
    }

    @Test(arguments: [0, 6, 8, 11])
    func landscapeOrientationsLockLandscape(_ orientation: Int) {
        #expect(AppShape(orientation: orientation) == .landscape)
    }

    @Test(arguments: [-1, 2, 3, 4, 5, 10, 13, 14])
    func everythingElseIsFree(_ orientation: Int) {
        #expect(AppShape(orientation: orientation) == .free)
    }

    @Test func undeclaredAppsOpenLikeAPhone() {
        #expect(AppShape.free.windowSize == AppShape.portrait.windowSize)
        #expect(AppShape.portrait.windowSize.height > AppShape.portrait.windowSize.width)
        #expect(AppShape.landscape.windowSize.width > AppShape.landscape.windowSize.height)
    }

    @Test func onlyLockedShapesKeepTheirProportions() {
        #expect(AppShape.portrait.keepsProportions)
        #expect(AppShape.landscape.keepsProportions)
        #expect(!AppShape.free.keepsProportions)
    }

    @Test func theDisplayStartsInTheWindowsOrientation() {
        for shape in [AppShape.portrait, .landscape, .free] {
            let display = shape.displaySize
            #expect((display.height > display.width) == (shape.windowSize.height > shape.windowSize.width))
        }
    }
}
