import Foundation

public struct AgentSession: Identifiable, Equatable, Sendable {
    public enum Source: String, Sendable { case claude, codex, cursor }

    public enum State: Equatable, Sendable {
        case working
        case waiting(String)
        case idle
        case finished

        /// Maps Claude Code's `~/.claude/sessions/<pid>.json` `status` field.
        public init?(claudeStatus: String?) {
            guard let status = claudeStatus?.lowercased() else { return nil }
            switch status {
            case "busy", "working", "running": self = .working
            case "idle": self = .idle
            default:
                let needsYou = ["input", "approval", "permission", "waiting"].contains { status.contains($0) }
                guard needsYou else { return nil }
                self = .waiting("Needs your input")
            }
        }

        public var isWaiting: Bool {
            if case .waiting = self { return true }
            return false
        }
    }

    public var id: String
    public var source: Source
    public var title: String
    public var state: State
    public var updatedAt: Date
    public var ownerBundleID: String?
    public var ownerPID: Int32?
    public var entrypoint: String?
    /// True when a live session file backs this session (it disappears with the file).
    public var fromFile: Bool
    /// Set when a Cursor `before...Execution` event has no matching `after...` yet; cleared once one
    /// arrives. `promotePendingCursor` turns a stale one into a waiting alert.
    public var pendingSince: Date?
    /// Extra detail for a state that does not otherwise carry one, for example Cursor's "Stopped with
    /// an error" on a finished session.
    public var message: String?
    /// The working directory, when the source reported one.
    public var cwd: String?
    /// The repository branch of `cwd`, filled in by the app; only used to tell same-titled sessions apart.
    public var branch: String?
    /// When the current (or last) turn began working. A wait in the middle does not restart it.
    public var workStartedAt: Date?

    public init(id: String, source: Source, title: String, state: State, updatedAt: Date,
                ownerBundleID: String? = nil, ownerPID: Int32? = nil, entrypoint: String? = nil, fromFile: Bool = false,
                pendingSince: Date? = nil, message: String? = nil, cwd: String? = nil, branch: String? = nil) {
        self.id = id
        self.source = source
        self.title = title
        self.state = state
        self.updatedAt = updatedAt
        self.ownerBundleID = ownerBundleID
        self.ownerPID = ownerPID
        self.entrypoint = entrypoint
        self.fromFile = fromFile
        self.pendingSince = pendingSince
        self.message = message
        self.cwd = cwd
        self.branch = branch
    }
}

public struct ClaudeSessionFile: Equatable, Sendable {
    public var pid: Int32
    public var sessionID: String
    public var name: String?
    public var cwd: String
    public var entrypoint: String?
    public var status: String?
    public var updatedAt: Date

    public init(pid: Int32, sessionID: String, name: String?, cwd: String, entrypoint: String?, status: String?, updatedAt: Date) {
        self.pid = pid
        self.sessionID = sessionID
        self.name = name
        self.cwd = cwd
        self.entrypoint = entrypoint
        self.status = status
        self.updatedAt = updatedAt
    }
}

public enum ClaudeSessionFileParser {
    public static func parse(_ data: Data) -> ClaudeSessionFile? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let pid = (object["pid"] as? NSNumber)?.int32Value,
              let sessionID = object["sessionId"] as? String else { return nil }
        let millis = (object["statusUpdatedAt"] as? NSNumber) ?? (object["updatedAt"] as? NSNumber) ?? (object["startedAt"] as? NSNumber)
        return ClaudeSessionFile(
            pid: pid, sessionID: sessionID, name: object["name"] as? String, cwd: object["cwd"] as? String ?? "",
            entrypoint: object["entrypoint"] as? String, status: object["status"] as? String,
            updatedAt: Date(timeIntervalSince1970: (millis?.doubleValue ?? 0) / 1000))
    }
}

public enum AgentTitle {
    public static func project(fromCWD cwd: String, fallback: String = "Claude Code") -> String {
        guard !cwd.isEmpty, !cwd.contains("/scratch-workspaces/") else { return fallback }
        if cwd.range(of: #"^/Users/[^/]+/?$"#, options: .regularExpression) != nil { return "Home" }
        if let worktree = worktree(in: cwd) { return "\(worktree.repo), \(worktree.name)" }
        let name = URL(fileURLWithPath: cwd).lastPathComponent
        return name.isEmpty ? fallback : name
    }

    /// `<repo>/.claude/worktrees/<name>` (or anything deeper inside it) names a worktree of `<repo>`.
    private static func worktree(in cwd: String) -> (repo: String, name: String)? {
        let parts = cwd.split(separator: "/").map(String.init)
        guard let marker = parts.indices.first(where: {
            $0 >= 1 && $0 + 2 < parts.count && parts[$0] == ".claude" && parts[$0 + 1] == "worktrees"
        }) else { return nil }
        return (parts[marker - 1], parts[marker + 2])
    }

    /// The branch named by the text of a repository HEAD file; nil for a detached HEAD.
    public static func branch(fromHead text: String) -> String? {
        let line = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "ref: refs/heads/"
        guard line.hasPrefix(prefix), line.count > prefix.count else { return nil }
        return String(line.dropFirst(prefix.count))
    }

    /// Sessions that would show the same title get a short tag: the branch when known, else the last four
    /// characters of the session id. If the branch does not separate them either, both are added.
    public static func distinguished(_ sessions: [AgentSession]) -> [AgentSession] {
        let groups = Dictionary(grouping: sessions, by: \.title)
        return sessions.map { session in
            guard let group = groups[session.title], group.count > 1 else { return session }
            var tagged = session
            let idTag = String(session.id.suffix(4))
            if let branch = session.branch, !branch.isEmpty {
                let sameBranch = group.filter { $0.branch == branch }.count > 1
                tagged.title = sameBranch ? "\(session.title) (\(branch) \(idTag))" : "\(session.title) (\(branch))"
            } else {
                tagged.title = "\(session.title) (\(idTag))"
            }
            return tagged
        }
    }
}

/// Merges hook events, live Claude session files and Codex rollouts into one list.
public struct AgentSessionStore: Sendable {
    public private(set) var sessions: [String: AgentSession] = [:] {
        didSet { trackOrder() }
    }
    /// The order sessions first appeared in, so list rows stay put while their state changes.
    private var firstSeen: [String: Int] = [:]
    private var nextSeen = 0

    public init() {}

    private mutating func trackOrder() {
        firstSeen = firstSeen.filter { sessions[$0.key] != nil }
        let fresh = sessions.values.filter { firstSeen[$0.id] == nil }
            .sorted { ($0.updatedAt, $0.id) < ($1.updatedAt, $1.id) }
        for session in fresh {
            firstSeen[session.id] = nextSeen
            nextSeen += 1
        }
    }

    /// Notes the moment a session starts working: from idle, finished or nothing, but not from a wait.
    private mutating func stampWork(_ id: String, was: AgentSession.State?, at time: Date) {
        guard sessions[id]?.state == .working, was != .working, was?.isWaiting != true else { return }
        sessions[id]?.workStartedAt = time
    }

    public mutating func apply(_ line: AgentHookLine) {
        let was = sessions[line.session]?.state
        defer { stampWork(line.session, was: was, at: line.time) }
        if line.event.hasPrefix("cursor.") {
            applyCursor(line)
            return
        }
        let state: AgentSession.State
        switch line.event {
        case "Notification":
            guard let notificationState = Self.state(forNotification: line) else { return }
            state = notificationState
        case "Stop": state = .finished
        case "UserPromptSubmit", "PreToolUse": state = .working
        case "SessionStart": state = .idle
        case "SessionEnd":
            sessions[line.session] = nil
            return
        default:
            return
        }
        var session = sessions[line.session] ?? AgentSession(
            id: line.session, source: .claude, title: AgentTitle.project(fromCWD: line.cwd),
            state: state, updatedAt: line.time)
        if let app = line.app { session.ownerBundleID = app }
        if !line.cwd.isEmpty { session.cwd = line.cwd }
        if line.time >= session.updatedAt {
            session.state = state
            session.updatedAt = line.time
        }
        sessions[line.session] = session
    }

    /// Claude Code also sends `Notification` when a finished turn has sat idle for a minute (`idle_prompt`)
    /// and after signing in (`auth_success`); neither needs the user. Only permission prompts and questions
    /// (`elicitation_dialog`) wait on him. Older versions send no type, so the idle message is matched too.
    /// Nil means the line changes nothing.
    static func state(forNotification line: AgentHookLine) -> AgentSession.State? {
        switch line.notificationType {
        case "idle_prompt": return .idle
        case "auth_success": return nil
        case nil where line.message?.hasPrefix("Claude is waiting for your input") == true: return .idle
        default: return .waiting(line.message ?? "Needs your input")
        }
    }

    /// Cursor has no "waiting on your approval" event: `cursor.pending` just records when a
    /// `before...Execution` fired, and `promotePendingCursor` later infers the wait from silence.
    private mutating func applyCursor(_ line: AgentHookLine) {
        if line.event == "cursor.sessionEnd" {
            sessions[line.session] = nil
            return
        }
        var session = sessions[line.session] ?? AgentSession(
            id: line.session, source: .cursor, title: AgentTitle.project(fromCWD: line.cwd, fallback: "Cursor"),
            state: .idle, updatedAt: line.time)
        if let app = line.app { session.ownerBundleID = app }
        if !line.cwd.isEmpty { session.cwd = line.cwd }
        guard line.time >= session.updatedAt else {
            sessions[line.session] = session
            return
        }
        session.updatedAt = line.time
        switch line.event {
        case "cursor.sessionStart":
            session.state = .idle
            session.pendingSince = nil
        case "cursor.prompt", "cursor.ran":
            session.state = .working
            session.pendingSince = nil
        case "cursor.pending":
            session.state = .working
            session.pendingSince = line.time
        case "cursor.stop":
            session.pendingSince = nil
            switch line.message {
            case "aborted":
                session.state = .idle
                session.message = nil
            case "error":
                session.state = .finished
                session.message = "Stopped with an error"
            default:
                session.state = .finished
                session.message = nil
            }
        default:
            break
        }
        sessions[line.session] = session
    }

    /// A cursor session whose `before...Execution` has had no matching `after...` for `seconds`
    /// probably needs the user; a later `cursor.ran` line clears it back to working (see `applyCursor`).
    public mutating func promotePendingCursor(now: Date, after seconds: TimeInterval = 4) {
        for id in sessions.keys {
            guard let session = sessions[id], session.source == .cursor,
                  let pendingSince = session.pendingSince, !session.state.isWaiting,
                  now.timeIntervalSince(pendingSince) >= seconds else { continue }
            sessions[id]?.state = .waiting("Cursor may need you")
        }
    }

    /// For the inbox replayed at launch: a hook-only session (no live session file) still waiting, or with a
    /// Cursor command pending, from more than `age` ago is almost certainly stale (its terminal was closed
    /// without a `SessionEnd`, or the command was rejected), so it comes back idle instead of alerting.
    public mutating func downgradeStaleAlerts(now: Date, olderThan age: TimeInterval = 10 * 60) {
        for (id, session) in sessions where !session.fromFile {
            if session.state.isWaiting, now.timeIntervalSince(session.updatedAt) >= age {
                sessions[id]?.state = .idle
            }
            if let pendingSince = session.pendingSince, now.timeIntervalSince(pendingSince) >= age {
                sessions[id]?.pendingSince = nil
                sessions[id]?.state = .idle
            }
        }
    }

    /// Drops every session from `source`, file-backed or not, when that source is turned off.
    public mutating func removeSessions(from source: AgentSession.Source) {
        sessions = sessions.filter { $0.value.source != source }
    }

    /// `files` must already be filtered to live processes.
    public mutating func sync(claudeFiles files: [ClaudeSessionFile]) {
        let live = Set(files.map(\.sessionID))
        sessions = sessions.filter { $0.value.source != .claude || !$0.value.fromFile || live.contains($0.key) }
        for file in files {
            var session = sessions[file.sessionID] ?? AgentSession(
                id: file.sessionID, source: .claude, title: "", state: .idle, updatedAt: .distantPast)
            if let name = file.name, !name.isEmpty { session.title = name }
            else { session.title = AgentTitle.project(fromCWD: file.cwd) }
            session.ownerPID = file.pid
            if !file.cwd.isEmpty { session.cwd = file.cwd }
            session.entrypoint = file.entrypoint
            session.fromFile = true
            let was = sessions[file.sessionID]?.state
            var changedAt: Date?
            if let fileState = AgentSession.State(claudeStatus: file.status), file.updatedAt >= session.updatedAt {
                session.state = fileState
                session.updatedAt = file.updatedAt
                changedAt = file.updatedAt
            }
            sessions[file.sessionID] = session
            if let changedAt { stampWork(file.sessionID, was: was, at: changedAt) }
        }
    }

    public mutating func sync(codex summaries: [CodexSessionSummary]) {
        let ids = Set(summaries.map(\.sessionID))
        sessions = sessions.filter { $0.value.source != .codex || ids.contains($0.key) }
        for summary in summaries {
            let old = sessions[summary.sessionID]
            defer { stampWork(summary.sessionID, was: old?.state, at: summary.updatedAt) }
            var session = AgentSession(
                id: summary.sessionID, source: .codex, title: AgentTitle.project(fromCWD: summary.cwd, fallback: "Codex"),
                state: summary.state, updatedAt: summary.updatedAt, ownerBundleID: "com.openai.codex",
                cwd: summary.cwd.isEmpty ? nil : summary.cwd)
            session.workStartedAt = old?.workStartedAt
            sessions[summary.sessionID] = session
        }
    }

    /// Sessions without a live file fade out: done ones after 15 minutes, anything after 2 hours.
    public mutating func prune(now: Date) {
        sessions = sessions.filter { _, session in
            guard !session.fromFile else { return true }
            let age = now.timeIntervalSince(session.updatedAt)
            if session.state == .finished { return age < 15 * 60 }
            return age < 2 * 3600
        }
    }

    public var sorted: [AgentSession] {
        sessions.values.sorted { lhs, rhs in
            if lhs.state.isWaiting != rhs.state.isWaiting { return lhs.state.isWaiting }
            let (left, right) = (firstSeen[lhs.id] ?? .max, firstSeen[rhs.id] ?? .max)
            return left == right ? lhs.id < rhs.id : left < right
        }
    }

    public var waiting: [AgentSession] { sorted.filter { $0.state.isWaiting } }
    public var anyWorking: Bool { sessions.values.contains { $0.state == .working } }
}
