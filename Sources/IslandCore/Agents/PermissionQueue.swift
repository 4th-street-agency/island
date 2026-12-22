import Foundation

/// One Claude Code permission prompt waiting for an answer (Isaac 2026-12-21: "approved, go with socket option").
public struct PendingPermission: Identifiable, Equatable, Sendable {
    public var id: String
    public var session: String
    public var cwd: String
    public var tool: String
    public var summary: String
    public var app: String?
    public var time: Date
    public var canAllowSession: Bool
    /// What "Allow for this session" would add, in words.
    public var sessionGrant: String?
    /// The tool's input holds more than the summary shows.
    public var leavesOut: Bool
    /// A `Write` with no text to write.
    public var emptiesFile: Bool

    public init(id: String, session: String, cwd: String, tool: String, summary: String, app: String?, time: Date,
                canAllowSession: Bool, sessionGrant: String? = nil, leavesOut: Bool = false, emptiesFile: Bool = false) {
        self.id = id
        self.session = session
        self.cwd = cwd
        self.tool = tool
        self.summary = summary
        self.app = app
        self.time = time
        self.canAllowSession = canAllowSession
        self.sessionGrant = sessionGrant
        self.leavesOut = leavesOut
        self.emptiesFile = emptiesFile
    }

    /// An offer that came without its description, or with one too long to show (a hook from another version of Island),
    /// is dropped: nobody allows what the card cannot name.
    public init(request: PermissionWireRequest) {
        self.init(id: request.id, session: request.session, cwd: request.cwd, tool: request.tool,
                  summary: request.summary, app: request.app, time: request.time,
                  canAllowSession: request.canAllowSession && request.sessionGrant.map(PermissionDecision.fits) == true,
                  sessionGrant: request.sessionGrant, leavesOut: request.leavesOut ?? false,
                  emptiesFile: request.emptiesFile ?? false)
    }
}

/// The waiting prompts, oldest first. Every removal returns what it took out, so only the first answer wins.
public struct PermissionQueue: Equatable, Sendable {
    /// The inbox events that mean a session has moved past a prompt answered in its terminal.
    public static let clearingEvents: Set<String> = ["PostToolUse", "UserPromptSubmit", "Stop", "SessionEnd"]

    public private(set) var items: [PendingPermission] = []

    public init() {}

    public var front: PendingPermission? { items.first }

    public var counter: String? { items.count > 1 ? "1 of \(items.count)" : nil }

    /// The menu bar items the card stands in for. A click on a session's own waiting item jumps to the terminal, and it
    /// has the same hand symbol as the prompt's, so it is left out while a prompt waits (Isaac 2026-12-22: "build both
    /// with the menu bar change").
    public var coveredActivityIDs: Set<String> {
        Set(items.flatMap { ["agent.\($0.session)", "agentPeek.\($0.session)"] })
    }

    /// False, and nothing changes, for an id already waiting.
    public mutating func add(_ pending: PendingPermission) -> Bool {
        guard !items.contains(where: { $0.id == pending.id }) else { return false }
        items.insert(pending, at: items.firstIndex { $0.time > pending.time } ?? items.endIndex)
        return true
    }

    public mutating func answer(_ id: String) -> PendingPermission? {
        remove(id: id)
    }

    public mutating func remove(id: String) -> PendingPermission? {
        items.firstIndex { $0.id == id }.map { items.remove(at: $0) }
    }

    public mutating func removeSession(_ session: String) -> [PendingPermission] {
        removeAll { $0.session == session }
    }

    /// Clears what an inbox line shows was answered in the terminal, and returns it. The inbox is read once a second but
    /// the socket is instant, so the line of the tool before can be read after the next prompt arrived: only a line
    /// strictly newer than the prompt clears it, and `PostToolUse` only a prompt for the same tool. Both times keep
    /// their fraction of a second through JSON, so a line in the same second still compares. An exact tie stays, the
    /// safe side: a card left up never answers anything, and the hook's transcript watch still ends it.
    public mutating func apply(_ line: AgentHookLine) -> [PendingPermission] {
        guard Self.clearingEvents.contains(line.event) else { return [] }
        return removeAll {
            $0.session == line.session && line.time > $0.time && (line.event != "PostToolUse" || line.tool == $0.tool)
        }
    }

    private mutating func removeAll(where matches: (PendingPermission) -> Bool) -> [PendingPermission] {
        let removed = items.filter(matches)
        items.removeAll(where: matches)
        return removed
    }
}

/// The card for the front prompt (Isaac 2026-12-21: "build the agent approve and deny").
public enum PermissionCard {
    public static let activityID = "agentPermission"
    /// The spec asks for a waiting agent's priority. 92 keeps the card above that session's own waiting pill (90) and
    /// its "needs you" peek (91), so they never cover it, and below the tray drop (95) and the HUD (100).
    public static let priority = 92
    /// How long a prompt must have been in front before a click or a key answers it, so a press meant for the previous
    /// prompt, or for what was under the pointer, never answers the next one (lead's safety ruling, 2026-12-22).
    public static let settle: TimeInterval = 0.5

    public static func mayAnswer(frontSince: Date, now: Date) -> Bool {
        now.timeIntervalSince(frontSince) >= settle
    }

    /// The one gate every answer passes, whatever was clicked or pressed: a real answer, to the prompt its button was
    /// drawn for, while that prompt is still in front and has settled, and "for this session" only when it was offered.
    public static func accepts(_ reply: PermissionReply, for id: String, in queue: PermissionQueue, frontSince: Date,
                               now: Date) -> Bool {
        guard reply != .dismiss, let front = queue.front, front.id == id else { return false }
        return (reply != .allowSession || front.canAllowSession) && mayAnswer(frontSince: frontSince, now: now)
    }

    public static func activity(for queue: PermissionQueue) -> LiveActivity? {
        guard let front = queue.front else { return nil }
        return LiveActivity(id: activityID, kind: .agentWaiting, presentation: .card, startedAt: front.time,
                            title: PermissionSummary.toolLabel(front.tool), subtitle: front.summary,
                            symbol: "hand.raised.fill", tintHex: "#FF5FA2", priority: priority)
    }

    /// The session's title as the Agents card shows it, else its project folder.
    public static func title(for pending: PendingPermission, sessions: [AgentSession]) -> String {
        PermissionSummary.visible(
            sessions.first { $0.id == pending.session }?.title ?? AgentTitle.project(fromCWD: pending.cwd))
    }
}

/// Y allows, S allows for this session, N denies (Isaac 2026-12-21). Only unmodified, only while the island has the
/// keyboard, the card is in front and the keys are armed (`PermissionArming`), so typing in the terminal never answers.
public enum PermissionKeys {
    public static func reply(for characters: String?, commandOptionOrControl: Bool, islandHasKeyboard: Bool,
                             cardInFront: Bool, armed: Bool, canAllowSession: Bool) -> PermissionReply? {
        guard !commandOptionOrControl, islandHasKeyboard, cardInFront, armed else { return nil }
        switch characters?.lowercased() {
        case "y": return .allow
        case "s": return canAllowSession ? .allowSession : nil
        case "n": return .deny
        default: return nil
        }
    }
}
