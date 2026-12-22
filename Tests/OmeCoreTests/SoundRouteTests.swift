import Foundation
import Testing
@testable import OmeCore

@Suite struct SoundRouteTests {
    @Test func startsOnTheMac() {
        #expect(SoundRoute().output == .mac)
    }

    @Test func followsTheSpeaker() {
        var route = SoundRoute()
        route.speakerChanged(connected: true)
        #expect(route.output == .phone)
        route.speakerChanged(connected: false)
        #expect(route.output == .mac)
    }

    @Test func choiceHoldsUntilTheSpeakerChanges() {
        var route = SoundRoute()
        route.speakerChanged(connected: true)
        route.choose(.mac)
        route.speakerChanged(connected: true)
        #expect(route.output == .mac)
        route.speakerChanged(connected: false)
        #expect(route.output == .mac)
        route.speakerChanged(connected: true)
        #expect(route.output == .phone)
    }

    @Test func choiceOfPhoneSurvivesReconnectsWithoutSpeaker() {
        var route = SoundRoute()
        route.choose(.phone)
        route.speakerChanged(connected: false)
        #expect(route.output == .phone)
    }

    @Test func remembersEachPhone() {
        let defaults = UserDefaults(suiteName: "SoundRouteTests-\(UUID())")!
        let routes = SoundRoutes(defaults: defaults)
        routes.update(serial: "A") { $0.choose(.phone) }
        #expect(SoundRoutes(defaults: defaults)["A"].output == .phone)
        #expect(SoundRoutes(defaults: defaults)["B"].output == .mac)
    }
}
