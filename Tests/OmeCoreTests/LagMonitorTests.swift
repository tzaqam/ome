import Foundation
import Testing
@testable import OmeCore

@Suite(.inSpanish) struct LagMonitorTests {
    @Test func steadyFramesAreNotLag() {
        var m = LagMonitor()
        for i in 0..<600 { m.frameArrived(pts: UInt64(i) * 16_666, at: Double(i) / 60) }
        #expect(!m.isLagging(at: 10))
    }

    @Test func stillScreenIsNotLag() {
        var m = LagMonitor()
        for i in 0..<60 { m.frameArrived(pts: UInt64(i) * 16_666, at: Double(i) / 60) }
        #expect(!m.isLagging(at: 30))
    }

    @Test func delayAboveHalfASecondIsLag() {
        var m = LagMonitor()
        for i in 0..<300 { m.frameArrived(pts: UInt64(i) * 16_666, at: Double(i) / 60 + (i > 120 ? 0.6 : 0)) }
        #expect(m.isLagging(at: 5))
    }

    @Test func delayUnderHalfASecondIsNotLag() {
        var m = LagMonitor()
        for i in 0..<300 { m.frameArrived(pts: UInt64(i) * 16_666, at: Double(i) / 60 + (i > 120 ? 0.3 : 0)) }
        #expect(!m.isLagging(at: 5))
    }

    @Test func shortDelayBlipIsNotLag() {
        var m = LagMonitor()
        for i in 0..<300 { m.frameArrived(pts: UInt64(i) * 16_666, at: Double(i) / 60 + (120...150 ~= i ? 0.6 : 0)) }
        #expect(!m.isLagging(at: 5))
    }
}

@Suite(.inSpanish) struct PhoneLoadTests {
    @Test func cpuFromTwoStatReads() {
        #expect(PhoneLoad.cpuBusy(first: "cpu  100 0 100 800 0 0 0 0 0 0", second: "cpu  200 0 200 1000 0 0 0 0 0 0") == 0.5)
        #expect(PhoneLoad.cpuBusy(first: "garbage", second: "cpu  1 2 3 4") == nil)
    }

    @Test func iowaitCountsAsIdle() {
        #expect(PhoneLoad.cpuBusy(first: "cpu  0 0 0 0 0 0 0", second: "cpu  50 0 0 25 25 0 0") == 0.5)
    }

    @Test func thermalStatusParsed() {
        #expect(PhoneLoad.thermalStatus(fromDumpsys: "IsStatusOverride: false\nThermal Status: 2\n") == 2)
        #expect(PhoneLoad.thermalStatus(fromDumpsys: "nothing") == nil)
    }

    @Test func culpritPicksTheBusiestSide() {
        #expect(LagCulprit.culprit(phoneBusy: 0.9, thermal: 0, macThermal: .nominal) == .phone)
        #expect(LagCulprit.culprit(phoneBusy: 0.2, thermal: 2, macThermal: .nominal) == .phone)
        #expect(LagCulprit.culprit(phoneBusy: 0.2, thermal: 0, macThermal: .serious) == .mac)
        #expect(LagCulprit.culprit(phoneBusy: 0.2, thermal: 0, macThermal: .nominal) == .connection)
        #expect(LagCulprit.culprit(phoneBusy: nil, thermal: nil, macThermal: .nominal) == .connection)
    }

    @Test func messageNamesTheAppAndTheCulprit() {
        #expect(LagCulprit.connection.message(for: "AliExpress") == "AliExpress va lento por la conexión")
        #expect(LagCulprit.phone.message(for: "BBVA") == "BBVA va lento por el teléfono")
        #expect(LagCulprit.mac.message(for: "BBVA") == "BBVA va lento por la Mac")
    }

    @Test func travelsBetweenProcessesByName() {
        #expect(LagCulprit(rawValue: LagCulprit.phone.rawValue) == .phone)
    }
}
