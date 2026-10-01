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
        #expect(AccessorySymbol.symbol(name: "Isaac's Trackpad", minorType: "Magic Trackpad") == "rectangle.and.hand.point.up.left.fill")
    }

    private let profiler = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Isaac’s AirPods Pro":{"device_address":"F8:D3:F0:68:F3:80","device_batteryLevelCase":"99%","device_batteryLevelLeft":"80%","device_batteryLevelRight":"76%","device_minorType":"Headphones"}},{"Isaac's Trackpad":{"device_address":"A0:78:17:E2:4F:A7","device_minorType":"Magic Trackpad"}},{"Isaac’s iPhone":{"device_address":"04:2E:C1:6F:C2:00","device_minorType":"None"}},{"Isaac’s HomePod":{"device_address":"94:EA:32:77:7A:B7"}}]}]}"#.utf8)

    @Test func announcementMatchesByAddressNotName() throws {
        // IOBluetooth gives a lowercase, dash separated address and may spell the name differently.
        let peek = try #require(AccessoryAnnouncement.make(reportedName: "Isaac's AirPods Pro", address: "f8-d3-f0-68-f3-80",
                                                           profilerJSON: profiler))
        #expect(peek.title == "Isaac’s AirPods Pro")
        #expect(peek.subtitle == "L 80% · R 76% · Case 99%")
        #expect(peek.symbol == "airpodspro")
    }

    @Test func announcementNamesTheKindWhenThereIsNoBattery() throws {
        let peek = try #require(AccessoryAnnouncement.make(reportedName: nil, address: "a0-78-17-e2-4f-a7", profilerJSON: profiler))
        #expect(peek.title == "Isaac's Trackpad")
        #expect(peek.subtitle == "Trackpad connected")
        #expect(AccessoryAnnouncement.kindLabel(minorType: "Headphones") == "Headphones connected")
        #expect(AccessoryAnnouncement.kindLabel(minorType: "Keyboard") == "Keyboard connected")
        #expect(AccessoryAnnouncement.kindLabel(minorType: "Mouse") == "Mouse connected")
        #expect(AccessoryAnnouncement.kindLabel(minorType: "Speaker") == "Speaker connected")
        #expect(AccessoryAnnouncement.kindLabel(minorType: "Gamepad") == "Controller connected")
    }

    @Test func announcementSkipsPhonesWatchesAndUnknownDevices() {
        #expect(AccessoryAnnouncement.make(reportedName: "Isaac’s iPhone", address: "04-2e-c1-6f-c2-00", profilerJSON: profiler) == nil)
        #expect(AccessoryAnnouncement.make(reportedName: nil, address: "94-ea-32-77-7a-b7", profilerJSON: profiler) == nil)
        #expect(AccessoryAnnouncement.make(reportedName: nil, address: "00-00-00-00-00-00", profilerJSON: profiler) == nil)
    }

    @Test func ringShowsTheLowerBudAndItsColour() throws {
        let peek = try #require(AccessoryAnnouncement.make(reportedName: nil, address: "f8-d3-f0-68-f3-80", profilerJSON: profiler))
        #expect(peek.ringLevel == 76)
        #expect(AccessoryAnnouncement.ringLevel(AccessoryBattery(name: "Mouse", minorType: "Mouse", main: 64, left: nil, right: nil, caseLevel: nil)) == 64)
        #expect(AccessoryAnnouncement.ringLevel(AccessoryBattery(name: "Pods", minorType: "Headphones", main: nil, left: nil, right: nil, caseLevel: 90)) == nil)
        #expect(AccessoryAnnouncement.ringTintHex(level: 76) == "#30D158")
        #expect(AccessoryAnnouncement.ringTintHex(level: 20) == "#FF9F0A")
        #expect(AccessoryAnnouncement.ringTintHex(level: 10) == "#FF453A")
        let trackpad = try #require(AccessoryAnnouncement.make(reportedName: nil, address: "a0-78-17-e2-4f-a7", profilerJSON: profiler))
        #expect(trackpad.ringLevel == nil)
    }

    @Test func videoFollowsTheModelFromItsProductID() {
        #expect(AccessoryVideo.name(productID: "0x2027", name: "Isaac’s AirPods Pro", maxColor: "midnight") == "airpods-pro-3")
        #expect(AccessoryVideo.name(productID: "0x2024", name: "AirPods Pro", maxColor: "midnight") == "airpods-pro-2")
        #expect(AccessoryVideo.name(productID: "0x2014", name: "AirPods Pro", maxColor: "midnight") == "airpods-pro-2")
        #expect(AccessoryVideo.name(productID: "0x200E", name: "AirPods Pro", maxColor: "midnight") == "airpods-pro")
        #expect(AccessoryVideo.name(productID: "0x2013", name: "AirPods", maxColor: "midnight") == "airpods-3")
        #expect(AccessoryVideo.name(productID: "0x2019", name: "AirPods", maxColor: "midnight") == "airpods-4")
        #expect(AccessoryVideo.name(productID: "0x201F", name: "Isaac’s AirPods Max", maxColor: "starlight") == "airpods-max-starlight")
    }

    @Test func videoFallsBackToTheNameAndSkipsOtherBrands() {
        #expect(AccessoryVideo.name(productID: nil, name: "Isaac’s AirPods Max", maxColor: "silver") == "airpods-max-silver")
        #expect(AccessoryVideo.name(productID: nil, name: "Isaac’s AirPods Pro", maxColor: "silver") == "airpods-pro-3")
        #expect(AccessoryVideo.name(productID: nil, name: "AirPods", maxColor: "silver") == "airpods-4")
        #expect(AccessoryVideo.name(productID: "0x2017", name: "Isaac’s Beats Studio Pro", maxColor: "silver") == nil)
        #expect(AccessoryVideo.name(productID: nil, name: "MX Master 3", maxColor: "silver") == nil)
    }

    @Test func profilerCarriesTheProductID() throws {
        let json = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Isaac’s AirPods Pro":{"device_address":"F8:D3:F0:68:F3:80","device_productID":"0x2027","device_minorType":"Headphones","device_batteryLevelLeft":"80%","device_batteryLevelRight":"76%"}}]}]}"#.utf8)
        let peek = try #require(AccessoryAnnouncement.make(reportedName: nil, address: "f8-d3-f0-68-f3-80", profilerJSON: json))
        #expect(peek.productID == "0x2027")
    }
}

/// Round 2 of sharing (2026-10-01): Island ships its own spin renders in Resources/AccessoryVideos and looks only there.
@Suite struct AccessoryVideoLookupTests {
    @Test func theExactRenderComesFirst() {
        #expect(AccessoryVideo.candidates(for: "airpods-pro-2").first == "airpods-pro-2")
        #expect(AccessoryVideo.candidates(for: "airpods-max-green").first == "airpods-max-green")
        #expect(AccessoryVideo.candidates(for: "airpods-3").first == "airpods-3")
    }

    @Test func aMissingRenderFallsBackWithinItsFamily() {
        #expect(AccessoryVideo.candidates(for: "airpods-pro") == ["airpods-pro", "airpods-pro-3"])
        #expect(AccessoryVideo.candidates(for: "airpods-max-sky-blue") == ["airpods-max-sky-blue", "airpods-max-midnight"])
        #expect(AccessoryVideo.candidates(for: "airpods-3") == ["airpods-3", "airpods-4"])
        // The family's own default is not listed twice.
        #expect(AccessoryVideo.candidates(for: "airpods-pro-3") == ["airpods-pro-3"])
        #expect(AccessoryVideo.candidates(for: "airpods-max-midnight") == ["airpods-max-midnight"])
        #expect(AccessoryVideo.candidates(for: "beats-studio") == ["beats-studio"])
    }

    @Test func rendersLiveOnlyInTheAppsOwnFolder() {
        #expect(AccessoryVideo.folder == "AccessoryVideos")
        for name in AccessoryVideo.allNames {
            for candidate in AccessoryVideo.candidates(for: name) {
                #expect(!candidate.contains("/"))
                #expect(!candidate.lowercased().contains("borrowed"))
            }
        }
    }

    @Test func everyNameTheAppCanAskForIsListed() {
        // One file per name `name(productID:name:maxColor:)` can return; the render tool writes exactly these.
        #expect(AccessoryVideo.allNames.count == 15)
        #expect(AccessoryVideo.allNames.contains("airpods-pro"))
        #expect(AccessoryVideo.allNames.contains("airpods-max-space-gray"))
        for color in AccessoryVideo.maxColors {
            #expect(AccessoryVideo.allNames.contains(AccessoryVideo.name(productID: "0x201f", name: "", maxColor: color)!))
        }
    }
}

/// macOS 27 sends AirPods connect notifications with no name or address, so Island finds what is new by comparing
/// the connected list with the one it last saw.
@Suite struct AccessoryArrivalTests {
    private func profiler(_ devices: [(String, String, String?)]) -> Data {
        let rows = devices.map { name, address, battery in
            let level = battery.map { #","device_batteryLevelLeft":"\#($0)","device_batteryLevelRight":"\#($0)""# } ?? ""
            return #"{"\#(name)":{"device_address":"\#(address)","device_minorType":"Headphones"\#(level)}}"#
        }
        return Data(#"{"SPBluetoothDataType":[{"device_connected":[\#(rows.joined(separator: ","))]}]}"#.utf8)
    }

    @Test func newlyConnectedDevicesAreTheOnesNotSeenBefore() {
        let before: Set<String> = ["E9:63:46:6C:71:8E"]
        let now = profiler([("MX Master 3", "E9:63:46:6C:71:8E", nil), ("Isaac’s AirPods Pro", "F8:D3:F0:68:F3:80", "64%")])
        let arrivals = AccessoryArrivals.newlyConnected(profilerJSON: now, previouslyConnected: before)
        #expect(arrivals.map(\.title) == ["Isaac’s AirPods Pro"])
        #expect(arrivals.first?.ringLevel == 64)
    }

    @Test func connectedAddressesNormalise() {
        let now = profiler([("Isaac’s AirPods Pro", "F8:D3:F0:68:F3:80", nil)])
        #expect(AccessoryArrivals.connectedAddresses(profilerJSON: now) == ["F8:D3:F0:68:F3:80"])
    }

    @Test func nothingNewMeansNoAnnouncement() {
        let now = profiler([("Isaac’s AirPods Pro", "F8:D3:F0:68:F3:80", "64%")])
        #expect(AccessoryArrivals.newlyConnected(profilerJSON: now, previouslyConnected: ["F8:D3:F0:68:F3:80"]).isEmpty)
    }
}

/// AirPods stay listed as connected in system_profiler while in their case, so their arrival is read from the
/// Bluetooth audio output appearing, matched to the listing by name.
@Suite struct AudioArrivalTests {
    private let profiler = Data(#"{"SPBluetoothDataType":[{"device_connected":[{"Isaac’s AirPods Pro":{"device_address":"F8:D3:F0:68:F3:80","device_minorType":"Headphones","device_productID":"0x2027","device_batteryLevelLeft":"64%","device_batteryLevelRight":"63%","device_batteryLevelCase":"91%"}}]}]}"#.utf8)

    @Test func anAudioOutputIsMatchedToItsAccessoryByName() throws {
        let peek = try #require(AccessoryArrivals.announcement(forAudioDevice: "Isaac’s AirPods Pro", profilerJSON: profiler))
        #expect(peek.title == "Isaac’s AirPods Pro")
        #expect(peek.ringLevel == 63)
        #expect(peek.productID == "0x2027")
    }

    @Test func straightAndCurlyApostrophesMatch() {
        #expect(AccessoryArrivals.announcement(forAudioDevice: "Isaac's AirPods Pro", profilerJSON: profiler) != nil)
    }

    @Test func anUnlistedOutputStillAnnouncesItsName() throws {
        let peek = try #require(AccessoryArrivals.announcement(forAudioDevice: "WH-1000XM5", profilerJSON: Data()))
        #expect(peek.title == "WH-1000XM5")
        #expect(peek.subtitle == "Headphones connected")
        #expect(peek.ringLevel == nil)
    }

    @Test func newAudioNamesAreTheOnesNotPresentBefore() {
        #expect(AccessoryArrivals.newNames(["Isaac’s AirPods Pro", "MacBook Air Speakers"], previous: ["MacBook Air Speakers"]) == ["Isaac’s AirPods Pro"])
    }
}
