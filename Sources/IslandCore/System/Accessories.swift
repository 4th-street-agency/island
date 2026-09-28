import Foundation

public struct AccessoryBattery: Equatable, Sendable {
    public var name: String
    public var minorType: String?
    public var main: Int?
    public var left: Int?
    public var right: Int?
    public var caseLevel: Int?

    public init(name: String, minorType: String?, main: Int?, left: Int?, right: Int?, caseLevel: Int?) {
        self.name = name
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
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sections = root["SPBluetoothDataType"] as? [[String: Any]] else { return [] }
        var result: [AccessoryBattery] = []
        for section in sections {
            for entry in section["device_connected"] as? [[String: Any]] ?? [] {
                for (name, value) in entry {
                    guard let info = value as? [String: Any] else { continue }
                    result.append(AccessoryBattery(
                        name: name, minorType: info["device_minorType"] as? String,
                        main: percent(info["device_batteryLevelMain"]), left: percent(info["device_batteryLevelLeft"]),
                        right: percent(info["device_batteryLevelRight"]), caseLevel: percent(info["device_batteryLevelCase"])))
                }
            }
        }
        return result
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
        case "speaker": return "hifispeaker.fill"
        case "gamepad", "game controller": return "gamecontroller.fill"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}
