import Foundation
import Testing
@testable import IslandCore

@Suite struct PowerWordingTests {
    func snap(ac: Bool, charging: Bool, percent: Int?) -> PowerSnapshot {
        PowerSnapshot(hasBattery: true, onAC: ac, charging: charging, percent: percent, lowPowerMode: false)
    }

    @Test func pluggingInWhileChargingSaysCharging() {
        let events = PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 60), to: snap(ac: true, charging: true, percent: 60), lowThreshold: 20)
        #expect(events == [.pluggedIn(60)])
    }

    @Test func pluggingInWithoutChargingSaysSo() {
        let events = PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 80), to: snap(ac: true, charging: false, percent: 80), lowThreshold: 20)
        #expect(events == [.pluggedInNotCharging(80)])
    }

    @Test func criticalFiresOnceWhenCrossingTenPercent() {
        let crossing = PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 11), to: snap(ac: false, charging: false, percent: 10), lowThreshold: 20)
        #expect(crossing == [.criticalBattery(10)])
        let below = PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 10), to: snap(ac: false, charging: false, percent: 9), lowThreshold: 20)
        #expect(below == [])
    }

    @Test func criticalComesAfterLowWhenOneStepCrossesBoth() {
        let events = PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 25), to: snap(ac: false, charging: false, percent: 8), lowThreshold: 20)
        #expect(events == [.lowBattery(8), .criticalBattery(8)])
    }

    @Test func noCriticalWhileOnPowerOrWhenTheLowAlertIsAlreadyThatLate() {
        #expect(PowerEventDetector.events(
            from: snap(ac: true, charging: true, percent: 11), to: snap(ac: true, charging: true, percent: 10), lowThreshold: 20) == [])
        #expect(PowerEventDetector.events(
            from: snap(ac: false, charging: false, percent: 11), to: snap(ac: false, charging: false, percent: 10), lowThreshold: 10)
            == [.lowBattery(10)])
    }
}
