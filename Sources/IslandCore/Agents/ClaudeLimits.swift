import Foundation

/// Claude subscription limits as Claude Code last reported them to its status line.
public struct ClaudeRateLimits: Codable, Equatable, Sendable {
    public struct Window: Codable, Equatable, Sendable {
        public var usedPercent: Double
        public var resetsAt: Date

        public init(usedPercent: Double, resetsAt: Date) {
            self.usedPercent = usedPercent
            self.resetsAt = resetsAt
        }
    }

    public var fiveHour: Window?
    public var sevenDay: Window?
    public var observedAt: Date

    public init(fiveHour: Window?, sevenDay: Window?, observedAt: Date) {
        self.fiveHour = fiveHour
        self.sevenDay = sevenDay
        self.observedAt = observedAt
    }

    public var isEmpty: Bool { fiveHour == nil && sevenDay == nil }

    /// Drops windows that have already reset; their old percentage no longer means anything.
    public func current(at now: Date) -> ClaudeRateLimits {
        ClaudeRateLimits(fiveHour: fiveHour.flatMap { $0.resetsAt > now ? $0 : nil },
                         sevenDay: sevenDay.flatMap { $0.resetsAt > now ? $0 : nil },
                         observedAt: observedAt)
    }
}

public enum ClaudeStatusLine {
    public static func limits(fromStatusLineInput data: Data, now: Date) -> ClaudeRateLimits? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let raw = object["rate_limits"] as? [String: Any] else { return nil }
        let limits = ClaudeRateLimits(fiveHour: window(raw["five_hour"]), sevenDay: window(raw["seven_day"]), observedAt: now)
        return limits.isEmpty ? nil : limits
    }

    public static func model(fromStatusLineInput data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return (object["model"] as? [String: Any])?["display_name"] as? String
    }

    /// What Claude Code shows in its status bar, for example "Opus 5.5 · 5h 42% · week 18%".
    public static func text(for limits: ClaudeRateLimits?, model: String?) -> String {
        var parts: [String] = []
        if let model, !model.isEmpty { parts.append(model) }
        if let window = limits?.fiveHour { parts.append("5h \(Int(window.usedPercent.rounded()))%") }
        if let window = limits?.sevenDay { parts.append("week \(Int(window.usedPercent.rounded()))%") }
        return parts.joined(separator: " · ")
    }

    private static func window(_ value: Any?) -> ClaudeRateLimits.Window? {
        guard let raw = value as? [String: Any],
              let used = (raw["used_percentage"] as? NSNumber)?.doubleValue,
              let resets = (raw["resets_at"] as? NSNumber)?.doubleValue else { return nil }
        return ClaudeRateLimits.Window(usedPercent: used, resetsAt: Date(timeIntervalSince1970: resets))
    }
}

/// Adds or removes Island's `statusLine` entry in `~/.claude/settings.json`.
/// A status line the user configured themselves is never replaced or removed.
public enum ClaudeStatusLineInstaller {
    public enum State: Equatable, Sendable {
        case notInstalled
        case installed
        case otherCommand(String)
    }

    public static let marker = "# island-statusline"

    public static func command(executable: String) -> String {
        HookFile.command(executable: executable, argument: "--statusline", marker: marker)
    }

    public static func state(of settings: [String: Any]) -> State {
        guard let line = settings["statusLine"] as? [String: Any] else { return .notInstalled }
        let command = line["command"] as? String ?? ""
        return command.contains(marker) ? .installed : .otherCommand(command)
    }

    public static func installing(into settings: [String: Any], command: String) -> [String: Any] {
        if case .otherCommand(_) = state(of: settings) { return settings }
        var result = settings
        result["statusLine"] = ["type": "command", "command": command, "padding": 0]
        return result
    }

    public static func removing(from settings: [String: Any]) -> [String: Any] {
        guard state(of: settings) == .installed else { return settings }
        var result = settings
        result["statusLine"] = nil
        return result
    }
}
