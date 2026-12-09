import Foundation

/// Antigravity's account quota as `agy usage --json` reports it (Isaac 2026-12-09). Models are grouped; each group
/// shares a 5 hour and a weekly limit. The CLI says what is left; this keeps what is used, like the other meters.
public struct AntigravityQuota: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var usedPercent: Double
        /// nil for a window nothing has used yet (the CLI gives no reset time then).
        public var resetsAt: Date?

        public init(usedPercent: Double, resetsAt: Date?) {
            self.usedPercent = usedPercent
            self.resetsAt = resetsAt
        }
    }

    public struct Group: Equatable, Sendable {
        public var name: String
        public var fiveHour: Window?
        public var weekly: Window?

        public init(name: String, fiveHour: Window?, weekly: Window?) {
            self.name = name
            self.fiveHour = fiveHour
            self.weekly = weekly
        }

        /// Whether any of this group's limit has gone.
        public var isUsed: Bool { (fiveHour?.usedPercent ?? 0) > 0 || (weekly?.usedPercent ?? 0) > 0 }

        public var shortLabel: String { Self.shortLabel(for: name) }

        /// "Gemini Models" -> "Gemini", "Claude and GPT models" -> "Claude/GPT"; anything else as it is.
        public static func shortLabel(for name: String) -> String {
            let words = name.split(separator: " ").map(String.init)
                .filter { $0.lowercased() != "models" && $0.lowercased() != "model" }
            guard !words.isEmpty, words.count < name.split(separator: " ").count else { return name }
            return words.filter { $0.lowercased() != "and" }.joined(separator: "/")
        }
    }

    public var groups: [Group]
    public var observedAt: Date

    public init(groups: [Group], observedAt: Date) {
        self.groups = groups
        self.observedAt = observedAt
    }
}

public enum AntigravityUsageParser {
    /// nil unless the CLI succeeded and reported at least one group.
    public static func parse(_ data: Data, now: Date) -> AntigravityQuota? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["status"] as? String == "SUCCESS",
              let command = object["command"] as? [String: Any],
              let payload = command["data"] as? [String: Any],
              let rawGroups = payload["groups"] as? [[String: Any]] else { return nil }
        let formatter = ISO8601DateFormatter()
        let groups: [AntigravityQuota.Group] = rawGroups.compactMap { raw in
            guard let name = raw["name"] as? String else { return nil }
            var group = AntigravityQuota.Group(name: name, fiveHour: nil, weekly: nil)
            for bucket in raw["buckets"] as? [[String: Any]] ?? [] {
                guard let remaining = (bucket["remaining_fraction"] as? NSNumber)?.doubleValue else { continue }
                let used = (1 - min(1, max(0, remaining))) * 100
                let window = AntigravityQuota.Window(
                    usedPercent: used, resetsAt: (bucket["reset_time"] as? String).flatMap(formatter.date(from:)))
                switch bucket["window"] as? String {
                case "5h": group.fiveHour = window
                case "weekly": group.weekly = window
                default: continue
                }
            }
            return group
        }
        return groups.isEmpty ? nil : AntigravityQuota(groups: groups, observedAt: now)
    }
}

/// When to run `agy usage` again. It asks Google's servers and takes about 2.5 s, so: once a minute at most while
/// Antigravity is in use (its files changed since the last read), otherwise every 15 minutes.
public enum AntigravityRefresh {
    public static let idleInterval: TimeInterval = 15 * 60
    public static let activeInterval: TimeInterval = 60

    public static func isDue(now: Date, lastFetch: Date?, lastActivity: Date?) -> Bool {
        guard let lastFetch else { return true }
        let since = now.timeIntervalSince(lastFetch)
        if since >= idleInterval { return true }
        if let lastActivity, lastActivity > lastFetch, since >= activeInterval { return true }
        return false
    }
}
