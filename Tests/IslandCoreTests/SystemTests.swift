import Foundation
import Testing
@testable import IslandCore

@Suite struct SystemTests {
    func snap(ac: Bool, percent: Int?, lowPower: Bool = false, battery: Bool = true) -> PowerSnapshot {
        PowerSnapshot(hasBattery: battery, onAC: ac, charging: ac, percent: percent, lowPowerMode: lowPower)
    }

    @Test func plugAndUnplug() {
        #expect(PowerEventDetector.events(from: snap(ac: false, percent: 80), to: snap(ac: true, percent: 80), lowThreshold: 20) == [.pluggedIn(80)])
        #expect(PowerEventDetector.events(from: snap(ac: true, percent: 80), to: snap(ac: false, percent: 80), lowThreshold: 20) == [.unplugged(80)])
    }

    @Test func lowBatteryFiresOnceWhenCrossingTheThreshold() {
        #expect(PowerEventDetector.events(from: snap(ac: false, percent: 21), to: snap(ac: false, percent: 20), lowThreshold: 20) == [.lowBattery(20)])
        #expect(PowerEventDetector.events(from: snap(ac: false, percent: 20), to: snap(ac: false, percent: 19), lowThreshold: 20) == [])
    }

    @Test func fullAndLowPowerMode() {
        #expect(PowerEventDetector.events(from: snap(ac: true, percent: 99), to: snap(ac: true, percent: 100), lowThreshold: 20) == [.fullyCharged])
        #expect(PowerEventDetector.events(from: snap(ac: false, percent: 50), to: snap(ac: false, percent: 50, lowPower: true), lowThreshold: 20) == [.lowPowerModeOn])
    }

    @Test func noEventsWithoutHistoryOrBattery() {
        #expect(PowerEventDetector.events(from: nil, to: snap(ac: true, percent: 80), lowThreshold: 20) == [])
        #expect(PowerEventDetector.events(from: snap(ac: false, percent: nil, battery: false),
                                          to: snap(ac: true, percent: nil, battery: false), lowThreshold: 20) == [])
    }

    @Test func parsesConnectedAirPods() throws {
        let json = #"{"SPBluetoothDataType":[{"device_connected":[{"Isaac's AirPods Pro":{"device_address":"AA:BB","device_batteryLevelCase":"50%","device_batteryLevelLeft":"80%","device_batteryLevelRight":"75%","device_minorType":"Headphones"}},{"MX Master 3S":{"device_batteryLevelMain":"64%","device_minorType":"Mouse"}}],"device_not_connected":[{"Magic Keyboard":{"device_minorType":"Keyboard"}}]}]}"#
        let accessories = BluetoothProfilerParser.connectedAccessories(fromJSON: Data(json.utf8))
        #expect(accessories.count == 2)
        let pods = try #require(accessories.first { $0.name == "Isaac's AirPods Pro" })
        #expect(pods.left == 80)
        #expect(pods.right == 75)
        #expect(pods.caseLevel == 50)
        #expect(pods.summary == "L 80% · R 75% · Case 50%")
        #expect(accessories.first { $0.name == "MX Master 3S" }?.summary == "64%")
    }

    @Test func accessorySymbols() {
        #expect(AccessorySymbol.symbol(name: "Isaac's AirPods Pro", minorType: "Headphones") == "airpodspro")
        #expect(AccessorySymbol.symbol(name: "AirPods Max", minorType: nil) == "airpodsmax")
        #expect(AccessorySymbol.symbol(name: "AirPods", minorType: nil) == "airpods")
        #expect(AccessorySymbol.symbol(name: "Beats Studio", minorType: "Headphones") == "beats.headphones")
        #expect(AccessorySymbol.symbol(name: "WH-1000XM5", minorType: "Headphones") == "headphones")
        #expect(AccessorySymbol.symbol(name: "MX Master 3S", minorType: "Mouse") == "computermouse.fill")
        #expect(AccessorySymbol.symbol(name: "Thing", minorType: nil) == "dot.radiowaves.left.and.right")
    }
}
