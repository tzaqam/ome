import Testing
@testable import OmeCore

@Suite struct MenuBarBadgeTests {
    func status(phone: PhoneState = .ready("X"), companion: CompanionState = .linked, notifications: Bool? = true,
                expired: Bool = false) -> SetupStatus {
        var s = SetupStatus(adbFound: true, phone: phone, companion: companion, macNotifications: notifications)
        s.phoneSearchExpired = expired
        return s
    }

    @Test func dimmedWhileNoPhone() {
        #expect(MenuBarBadge.for(status(phone: .missing, companion: .waiting)) == .dimmed)
    }

    @Test func attentionWhenSomethingToFix() {
        #expect(MenuBarBadge.for(status(phone: .missing, companion: .waiting, expired: true)) == .attention)
        #expect(MenuBarBadge.for(status(phone: .unauthorized, companion: .waiting)) == .attention)
        #expect(MenuBarBadge.for(status(companion: .failed("x"))) == .attention)
    }

    @Test func normalWhenWorkingEvenWithoutNotifications() {
        #expect(MenuBarBadge.for(status()) == .normal)
        #expect(MenuBarBadge.for(status(notifications: false)) == .normal)
        #expect(MenuBarBadge.for(status(companion: .waiting)) == .normal)
    }
}
