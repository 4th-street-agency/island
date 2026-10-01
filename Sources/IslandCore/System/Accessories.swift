import Foundation

public struct AccessoryBattery: Equatable, Sendable {
    public var name: String
    /// Uppercase, colon separated, as system_profiler prints it ("F8:D3:F0:68:F3:80").
    public var address: String?
    /// "0x2027" style, which tells AirPods generations apart.
    public var productID: String?
    public var minorType: String?
    public var main: Int?
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?

    public init(name: String, address: String? = nil, productID: String? = nil, minorType: String?,
                main: Int?, left: Int?, right: Int?, caseLevel: Int?) {
        self.name = name
        self.address = address
        self.productID = productID
        self.minorType = minorType
        self.main = main
        self.left = left
        self.right = right
        self.caseLevel = caseLevel
    }

    /// "L 80% · R 75% · Case 50%" for earbuds, "64%" for single-battery devices.
    public var summary: String? {
        var parts: [String] = []
        if let left { parts.append("L \(left)%") }
        if let right { parts.append("R \(right)%") }
        if let caseLevel { parts.append("Case \(caseLevel)%") }
        if parts.isEmpty, let main { parts.append("\(main)%") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// Parses `system_profiler SPBluetoothDataType -json`.
public enum BluetoothProfilerParser {
    public static func connectedAccessories(fromJSON data: Data) -> [AccessoryBattery] {
        accessories(fromJSON: data, sections: ["device_connected"])
    }

    /// Every paired device, connected ones first, then the rest (system_profiler's device_not_connected).
    public static func pairedAccessories(fromJSON data: Data) -> [AccessoryBattery] {
        accessories(fromJSON: data, sections: ["device_connected", "device_not_connected"])
    }

    private static func accessories(fromJSON data: Data, sections keys: [String]) -> [AccessoryBattery] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var result: [AccessoryBattery] = []
        for key in keys {
        for section in sections {
            for entry in section[key] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    result.append(AccessoryBattery(
                        name: name, address: (info["device_address"] as? String).map(normalizedAddress),
                        productID: info["device_productID"] as? String,
                        minorType: info["device_minorType"] as? String,
                        main: percent(info["device_batteryLevelMain"]), left: percent(info["device_batteryLevelLeft"]),
                        right: percent(info["device_batteryLevelRight"]), caseLevel: percent(info["device_batteryLevelCase"])))
                }
            }
        }
        }
        return result
    }

    /// "f8-d3-f0-68-f3-80" (IOBluetooth) and "F8:D3:F0:68:F3:80" (system_profiler) both become the latter.
    public static func normalizedAddress(_ address: String) -> String {
        address.uppercased().replacingOccurrences(of: "-", with: ":")
    }

    private static func percent(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        guard let text = value as? String else { return nil }
        return Int(text.trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
    }
}

public enum AccessorySymbol {
    public static func symbol(name: String, minorType: String?) -> String {
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpodsmax" }
        if lower.contains("airpods pro") { return "airpodspro" }
        if lower.contains("airpods") { return "airpods" }
        if lower.contains("beats") { return "beats.headphones" }
        switch minorType?.lowercased() {
        case "headphones", "headset": return "headphones"
        case "mouse": return "computermouse.fill"
        case "keyboard": return "keyboard.fill"
        case "magic trackpad", "trackpad": return "rectangle.and.hand.point.up.left.fill"
        case "speaker": return "hifispeaker.fill"
        case "gamepad", "game controller": return "gamecontroller.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

/// What the island says when a Bluetooth accessory connects.
public struct AccessoryAnnouncement: Equatable, Sendable {
    public var title: String
    public var subtitle: String
    public var symbol: String
    /// 0...100 for the battery ring, nil when the device reports no battery (then it stays a text peek).
    public var ringLevel: Int? = nil
    public var productID: String? = nil
    /// The device's normalised address, so repeats can be told apart.
    public var address: String? = nil

    /// Kinds worth a peek. Phones, watches, HomePods and computers report no kind ("None" or missing) and
    /// connect on their own for Handoff, so they never get one.
    static let announcedKinds: Set<String> = ["headphones", "headset", "speaker", "keyboard", "mouse",
                                             "magic trackpad", "trackpad", "gamepad", "game controller"]

    /// Matches the device by address (names differ in apostrophes and can be missing), and returns nil for
    /// devices that are not accessories or that system_profiler does not list as connected.
    public static func make(reportedName: String?, address: String, profilerJSON: Data) -> AccessoryAnnouncement? {
        let key = BluetoothProfilerParser.normalizedAddress(address)
        guard let device = BluetoothProfilerParser.connectedAccessories(fromJSON: profilerJSON).first(where: { $0.address == key }),
              let kind = device.minorType, announcedKinds.contains(kind.lowercased()) else { return nil }
        let name = device.name.isEmpty ? (reportedName ?? "") : device.name
        guard !name.isEmpty else { return nil }
        return AccessoryAnnouncement(title: name, subtitle: device.summary ?? kindLabel(minorType: kind),
                                     symbol: AccessorySymbol.symbol(name: name, minorType: kind),
                                     ringLevel: ringLevel(device), productID: device.productID, address: device.address)
    }

    /// The level that runs out first: the lower bud for earbuds, the main battery otherwise. The case alone
    /// does not count, because it is not what is in the user's ears.
    public static func ringLevel(_ device: AccessoryBattery) -> Int? {
        let buds = [device.left, device.right].compactMap { $0 }
        return buds.min() ?? device.main
    }

    /// Green above 20%, amber at 20% or below, red at 10% or below (Apple's system colours).
    public static func ringTintHex(level: Int) -> String {
        if level <= 10 { return "#FF453A" }
        if level <= 20 { return "#FF9F0A" }
        return "#30D158"
    }

    public static func kindLabel(minorType: String?) -> String {
        switch minorType?.lowercased() {
        case "headphones", "headset": return "Headphones connected"
        case "speaker": return "Speaker connected"
        case "keyboard": return "Keyboard connected"
        case "mouse": return "Mouse connected"
        case "magic trackpad", "trackpad": return "Trackpad connected"
        case "gamepad", "game controller": return "Controller connected"
        default: return "Connected"
        }
    }
}

/// Which spinning video shows a connected accessory: macOS's own banner loop when the Mac has one
/// (`SystemBanner`, `sources`), else one of Island's own renders (tools/airpods-renders), committed in
/// Resources/AccessoryVideos and bundled under the same folder name in every build.
public enum AccessoryVideo {
    /// The app bundle's resource folder holding the renders; the only place Island looks for its own.
    public static let folder = "AccessoryVideos"

    /// Every name `name(productID:name:maxColor:)` can return, so one file each.
    public static var allNames: [String] {
        ["airpods-pro", "airpods-pro-2", "airpods-pro-3", "airpods-3", "airpods-4"] + maxColors.map { "airpods-max-\($0)" }
    }

    /// The files to try for a name, in order: its own render, then its family's main one (a missing colour of
    /// AirPods Max shows midnight, an older Pro the current Pro, AirPods 3 the 4), so a gap never drops to the symbol.
    public static func candidates(for name: String) -> [String] {
        let family: String?
        if name.hasPrefix("airpods-max-") { family = "airpods-max-midnight" }
        else if name.hasPrefix("airpods-pro") { family = "airpods-pro-3" }
        else if name == "airpods-3" { family = "airpods-4" }
        else { family = nil }
        guard let family, family != name else { return [name] }
        return [name, family]
    }

    /// Apple product IDs for AirPods, from system_profiler's device_productID.
    static let byProductID: [String: String] = [
        "0x200e": "airpods-pro", "0x2014": "airpods-pro-2", "0x2024": "airpods-pro-2", "0x2027": "airpods-pro-3",
        "0x2013": "airpods-3", "0x2019": "airpods-4", "0x201b": "airpods-4",
    ]
    static let maxProductIDs: Set<String> = ["0x200a", "0x201f"]
    public static let maxColors = ["midnight", "starlight", "blue", "purple", "orange",
                                   "space-gray", "silver", "sky-blue", "green", "red"]

    /// nil means no video: the island shows the SF Symbol instead (Beats, other brands, older AirPods).
    public static func name(productID: String?, name: String, maxColor: String) -> String? {
        let color = maxColors.contains(maxColor) ? maxColor : "midnight"
        if let id = productID?.lowercased() {
            if maxProductIDs.contains(id) { return "airpods-max-\(color)" }
            if let video = byProductID[id] { return video }
        }
        let lower = name.lowercased()
        if lower.contains("airpods max") { return "airpods-max-\(color)" }
        if lower.contains("airpods pro") { return "airpods-pro-3" }
        if lower.contains("airpods") { return "airpods-4" }
        return nil
    }
}

/// Finds accessories that just connected by comparing system_profiler's connected list with the last one seen.
/// macOS 27 delivers AirPods connect notifications with no name or address, so the notification is only a
/// trigger; this list is the source of truth.
public enum AccessoryArrivals {
    public static func connectedAddresses(profilerJSON: Data) -> Set<String> {
        Set(BluetoothProfilerParser.connectedAccessories(fromJSON: profilerJSON).compactMap(\.address))
    }

    /// Names in `current` that were not in `previous`, in a stable order.
    public static func newNames(_ current: Set<String>, previous: Set<String>) -> [String] {
        current.subtracting(previous).sorted()
    }

    /// A Bluetooth audio output that just appeared (AirPods and other headphones): matched to system_profiler's
    /// listing by name for battery and model; when it is not listed, still announced by name as headphones.
    public static func announcement(forAudioDevice name: String, profilerJSON: Data) -> AccessoryAnnouncement? {
        let key = matchKey(name)
        if let device = BluetoothProfilerParser.connectedAccessories(fromJSON: profilerJSON).first(where: { matchKey($0.name) == key }),
           let address = device.address,
           let peek = AccessoryAnnouncement.make(reportedName: name, address: address, profilerJSON: profilerJSON) {
            return peek
        }
        guard !name.isEmpty else { return nil }
        // Not listed as connected yet (the first connection after launch): the paired list still knows the model.
        let paired = BluetoothProfilerParser.pairedAccessories(fromJSON: profilerJSON).first { matchKey($0.name) == key }
        let kind = paired?.minorType ?? "Headphones"
        return AccessoryAnnouncement(title: paired?.name ?? name, subtitle: AccessoryAnnouncement.kindLabel(minorType: kind),
                                     symbol: AccessorySymbol.symbol(name: name, minorType: kind),
                                     productID: paired?.productID, address: paired?.address)
    }

    private static func matchKey(_ name: String) -> String {
        name.replacingOccurrences(of: "\u{2019}", with: "'").lowercased().trimmingCharacters(in: .whitespaces)
    }

    /// Announcements for every connected accessory whose address was not connected before, in listing order.
    public static func newlyConnected(profilerJSON: Data, previouslyConnected: Set<String>) -> [AccessoryAnnouncement] {
        BluetoothProfilerParser.connectedAccessories(fromJSON: profilerJSON)
            .compactMap(\.address)
            .filter { !previouslyConnected.contains($0) }
            .compactMap { AccessoryAnnouncement.make(reportedName: nil, address: $0, profilerJSON: profilerJSON) }
    }
}
