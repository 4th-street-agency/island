import Foundation

public struct CodexRateLimits: Equatable, Sendable {
    public struct Window: Equatable, Sendable {
        public var usedPercent: Double
        public var windowMinutes: Int
        public var resetsAt: Date

        public init(usedPercent: Double, windowMinutes: Int, resetsAt: Date) {
            self.usedPercent = usedPercent
            self.windowMinutes = windowMinutes
            self.resetsAt = resetsAt
        }
    }

    /// The 5 hour window.
    public var primary: Window?
    /// The weekly window.
    public var secondary: Window?
    public var plan: String?
    public var observedAt: Date
}

public struct CodexSessionSummary: Equatable, Sendable {
    public var sessionID: String
    public var cwd: String
    public var state: AgentSession.State
    public var updatedAt: Date
    public var limits: CodexRateLimits?

    public init(sessionID: String, cwd: String, state: AgentSession.State, updatedAt: Date, limits: CodexRateLimits?) {
        self.sessionID = sessionID
        self.cwd = cwd
        self.state = state
        self.updatedAt = updatedAt
        self.limits = limits
    }
}

public enum CodexRolloutParser {
    private static let workingEvents: Set<String> = [
        "task_started", "user_message", "agent_message", "agent_reasoning",
        "exec_command_begin", "exec_command_end", "patch_apply_begin", "patch_apply_end",
    ]

    /// `lines` are rollout JSONL lines in file order (typically the first line plus the file's tail).
    public static func summarize(_ lines: [Substring], fallbackID: String?) -> CodexSessionSummary? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var id: String?
        var cwd = ""
        var state: AgentSession.State = .idle
        var updated: Date?
        var limits: CodexRateLimits?

        for line in lines {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
            let time = (object["timestamp"] as? String).flatMap { formatter.date(from: $0) }
            if let time { updated = max(updated ?? time, time) }
            let type = object["type"] as? String
            let payload = object["payload"] as? [String: Any] ?? [:]
            if type == "session_meta" {
                id = payload["id"] as? String ?? payload["session_id"] as? String
                cwd = payload["cwd"] as? String ?? ""
                continue
            }
            guard type == "event_msg", let kind = payload["type"] as? String else { continue }
            if kind == "task_complete" {
                state = .finished
            } else if kind.contains("approval_request") {
                state = .waiting("Codex needs your approval")
            } else if workingEvents.contains(kind) {
                state = .working
            } else if kind == "token_count", let raw = payload["rate_limits"] as? [String: Any], let time {
                limits = CodexRateLimits(primary: window(raw["primary"]), secondary: window(raw["secondary"]),
                                         plan: raw["plan_type"] as? String, observedAt: time)
            }
        }
        guard let sessionID = id ?? fallbackID, let updated else { return nil }
        return CodexSessionSummary(sessionID: sessionID, cwd: cwd, state: state, updatedAt: updated, limits: limits)
    }

    private static func window(_ value: Any?) -> CodexRateLimits.Window? {
        guard let raw = value as? [String: Any],
              let used = (raw["used_percent"] as? NSNumber)?.doubleValue,
              let minutes = (raw["window_minutes"] as? NSNumber)?.intValue,
              let resets = (raw["resets_at"] as? NSNumber)?.doubleValue else { return nil }
        return CodexRateLimits.Window(usedPercent: used, windowMinutes: minutes, resetsAt: Date(timeIntervalSince1970: resets))
    }
}
