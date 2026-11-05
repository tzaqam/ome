import Foundation
import Testing
@testable import OmeCore

@Suite(.inSpanish) struct SetupStatusTests {
    let ready = SetupStatus(adbFound: true, phone: .ready("SM-G975F"), companion: .linked, macNotifications: true)

    @Test func waitsInOrder() {
        let status = SetupStatus(adbFound: true, phone: .missing, companion: .waiting, macNotifications: true)
        #expect(status.state(of: .adb) == .done)
        #expect(status.state(of: .phone) == .waiting)
        #expect(status.state(of: .companion) == .waiting)
        #expect(status.state(of: .notifications) == .done)
        let noAdb = SetupStatus(adbFound: false, phone: .missing, companion: .waiting, macNotifications: nil)
        #expect(noAdb.state(of: .adb) == .failed("Instala adb: brew install android-platform-tools"))
        #expect(noAdb.state(of: .notifications) == .waiting)
    }

    @Test func unauthorizedIsAnError() {
        var status = ready
        status.phone = .unauthorized
        #expect(status.state(of: .phone) == .failed("Autoriza esta Mac en el teléfono"))
        #expect(status.state(of: .companion) == .waiting)
    }

    @Test func deniedNotificationsFail() {
        var status = ready
        status.macNotifications = false
        #expect(status.state(of: .notifications) == .failed("Notificaciones desactivadas"))
        #expect(status.isComplete)
        status.companion = .waiting
        #expect(!status.isComplete)
    }

    @Test func completeWhenAllDone() {
        #expect(ready.isComplete)
        #expect(SetupStep.allCases.allSatisfy { ready.state(of: $0) == .done })
    }

    @Test func companionFailureIsAnErrorNotAWait() {
        let s = SetupStatus(adbFound: true, phone: .ready("X"), companion: .failed("No se pudo instalar"), macNotifications: true)
        #expect(s.state(of: .companion) == .failed("No se pudo instalar"))
        #expect(s.blockingError == "No se pudo instalar")
    }

    @Test func missingPhoneTurnsIntoAnErrorAfterTheSearch() {
        var s = SetupStatus(adbFound: true, phone: .missing, companion: .waiting, macNotifications: nil)
        #expect(s.state(of: .phone) == .waiting)
        s.phoneSearchExpired = true
        #expect(s.state(of: .phone) == .failed("Activa la depuración USB"))
    }

    @Test func phoneStateIgnoresNetworkDevices() {
        let wifi = AdbDevice(serial: "192.0.2.2:5555", state: "device", model: "X", isUSB: false)
        #expect(PhoneState.from([wifi]) == .missing)
        let locked = AdbDevice(serial: "R58", state: "unauthorized", model: nil, isUSB: true)
        #expect(PhoneState.from([wifi, locked]) == .unauthorized)
        let usb = AdbDevice(serial: "R58", state: "device", model: "SM_G975F", isUSB: true)
        #expect(PhoneState.from([locked, usb]) == .ready("SM_G975F"))
        #expect(PhoneState.from([AdbDevice(serial: "R58", state: "device", model: nil, isUSB: true)]) == .ready("R58"))
    }
}

@Suite(.inSpanish) struct BridgeProgressTests {
    func status(adb: Bool = true, phone: PhoneState = .ready("SM-T870"), companion: Bool = true,
                notifications: Bool? = true) -> SetupStatus {
        SetupStatus(adbFound: adb, phone: phone, companion: companion ? .linked : .waiting, macNotifications: notifications)
    }

    @Test func bridgeLightsUpToTheLastReadyStep() {
        #expect(status(adb: false, phone: .missing, companion: false).bridgeProgress == 0)
        #expect(status(phone: .missing, companion: false).bridgeProgress == 0.25)
        #expect(status(companion: false).bridgeProgress == 0.5)
        #expect(status().bridgeProgress == 1)
    }

    @Test func notificationsDoNotHoldTheBridgeBack() {
        #expect(status(notifications: false).bridgeProgress == 1)
    }

    @Test func blockingErrorIsTheFirstFailure() {
        #expect(status(phone: .unauthorized, companion: false, notifications: false).blockingError == "Autoriza esta Mac en el teléfono")
        #expect(status(notifications: false).blockingError == "Notificaciones desactivadas")
        #expect(status().blockingError == nil)
    }

    @Test func phoneNameOnlyWhenReady() {
        #expect(status().phoneName == "SM-T870")
        #expect(status(phone: .unauthorized).phoneName == nil)
    }
}

@Suite struct PhoneSearchTests {
    let t0 = Date(timeIntervalSince1970: 0)

    @Test func expiresAfterFiveSecondsDuringFirstUse() {
        var search = PhoneSearch()
        let first = search.expired(phone: .missing, firstUse: true, at: t0)
        let later = search.expired(phone: .missing, firstUse: true, at: t0 + 5)
        let found = search.expired(phone: .ready("X"), firstUse: true, at: t0 + 6)
        #expect(!first)
        #expect(later)
        #expect(!found)
    }

    @Test func unpluggedAfterSetupNeverExpires() {
        var search = PhoneSearch()
        _ = search.expired(phone: .missing, firstUse: false, at: t0)
        let later = search.expired(phone: .missing, firstUse: false, at: t0 + 600)
        #expect(!later)
    }
}

@Suite struct BoundPhoneStateTests {
    let a = AdbDevice(serial: "RZ8T00TEST1", state: "device", model: "A", isUSB: true)
    let b = AdbDevice(serial: "RZ8T00TEST2", state: "unauthorized", model: nil, isUSB: true)

    @Test func boundPhoneWins() {
        #expect(PhoneState.from([a, b], bound: "RZ8T00TEST2") == .unauthorized)
        #expect(PhoneState.from([a], bound: "RZ8T00TEST2") == .missing)
        #expect(PhoneState.from([a, b], bound: nil) == .ready("A"))
    }
}
