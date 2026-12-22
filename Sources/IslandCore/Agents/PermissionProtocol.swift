import Foundation

/// What Island sends back to a waiting `Island --permission`, one word per line. `dismiss` means the terminal answered
/// first, so the hook prints nothing.
public enum PermissionReply: String, Sendable {
    case allow, allowSession, deny, dismiss
}

/// Claude Code's `PermissionRequest` hook stdin (fields measured on Claude Code 2.1.354, 2026-12-21).
public struct PermissionHookInput {
    public var session: String
    public var cwd: String
    public var transcriptPath: String?
    public var tool: String
    public var input: [String: Any]
    public var suggestions: [[String: Any]]

    public init(session: String, cwd: String, transcriptPath: String?, tool: String, input: [String: Any],
                suggestions: [[String: Any]]) {
        self.session = session
        self.cwd = cwd
        self.transcriptPath = transcriptPath
        self.tool = tool
        self.input = input
        self.suggestions = suggestions
    }

    /// Nil when it is not a usable permission request (no session or no tool).
    public static func parse(_ data: Data) -> PermissionHookInput? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let session = object["session_id"] as? String, !session.isEmpty,
              let tool = object["tool_name"] as? String, !tool.isEmpty else { return nil }
        return PermissionHookInput(session: session, cwd: object["cwd"] as? String ?? "",
                                   transcriptPath: object["transcript_path"] as? String, tool: tool,
                                   input: object["tool_input"] as? [String: Any] ?? [:],
                                   suggestions: (object["permission_suggestions"] as? [Any] ?? [])
                                       .compactMap { $0 as? [String: Any] })
    }
}

/// The one line a waiting hook sends Island (Isaac 2026-12-21: "approved, go with socket option").
///
/// It carries the one line `summary` made in the hook instead of the raw tool input, because a `Write` holds a whole
/// file and Island only draws one line. It carries no transcript path, because only the hook watches the transcript.
public struct PermissionWireRequest: Codable, Equatable, Sendable {
    public var id: String
    public var session: String
    public var cwd: String
    public var tool: String
    public var summary: String
    /// Bundle id of the app the session runs in, by the same rule as the inbox lines.
    public var app: String?
    public var time: Date
    /// Whether Claude Code offered something "Allow for this session" can use. The card hides the button without it.
    public var canAllowSession: Bool
    /// What "Allow for this session" would add, in words (`PermissionDecision.sessionGrant`). Absent when nothing is offered.
    public var sessionGrant: String?

    public init(id: String, session: String, cwd: String, tool: String, summary: String, app: String?, time: Date,
                canAllowSession: Bool, sessionGrant: String? = nil) {
        self.id = id
        self.session = session
        self.cwd = cwd
        self.tool = tool
        self.summary = summary
        self.app = app
        self.time = time
        self.canAllowSession = canAllowSession
        self.sessionGrant = sessionGrant
    }

    public static func make(from input: PermissionHookInput, id: String, environment: [String: String],
                            now: Date) -> PermissionWireRequest {
        PermissionWireRequest(id: id, session: input.session, cwd: input.cwd, tool: input.tool,
                              summary: PermissionSummary.line(tool: input.tool, input: input.input),
                              app: AgentHookCompactor.app(environment: environment), time: now,
                              canAllowSession: PermissionDecision.canAllowSession(input),
                              sessionGrant: PermissionDecision.sessionGrant(input))
    }

    public func encodedLine() -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ data: Data) -> PermissionWireRequest? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(PermissionWireRequest.self, from: data)
    }
}

/// What the tool wants to do, on one line.
public enum PermissionSummary {
    public static let maxLength = 600
    /// Ends a summary that lost text here, so nobody takes it for the whole command (lead's ruling, 2026-12-22: nobody
    /// approves something the card did not let them see).
    public static let cutMark = " … (cut, see the terminal)"

    private static let mcpPrefix = "mcp__"
    private static let onlyKey = ["Bash": "command", "Edit": "file_path", "Write": "file_path"]
    private static let preferredKeys = ["file_path", "notebook_path", "path", "url", "pattern", "query", "prompt",
                                        "description", "command"]

    /// Bash is its command, Edit and Write the file path, an MCP tool "server: tool". Without that value those stay
    /// blank, because a description or the file's text could pass for what is being approved. Anything else is the
    /// first number or string that is not blank under `preferredKeys`, then under the other keys in alphabetical order:
    /// Foundation's JSON objects keep no key order, so "first input value" needs a fixed rule. Whitespace and newlines
    /// collapse to single spaces, and past `maxLength` the middle is cut, so the start and the end both stay readable,
    /// and `cutMark` follows.
    public static func line(tool: String, input: [String: Any]) -> String {
        let raw: String
        if let name = mcpName(tool) {
            raw = name
        } else if let key = onlyKey[tool] {
            raw = text(input[key]) ?? ""
        } else {
            raw = (preferredKeys + input.keys.sorted()).lazy.compactMap { text(input[$0]) }.first ?? ""
        }
        let line = oneLine(raw)
        guard line.count > maxLength else { return line }
        return line.prefix(maxLength / 2 - 1) + "…" + line.suffix(maxLength / 2) + cutMark
    }

    /// A summary without its `cutMark`, and whether it had one. The card draws the mark on a line of its own, where
    /// fitting the text to the card cannot hide it.
    public static func parts(of summary: String) -> (text: String, isCut: Bool) {
        summary.hasSuffix(cutMark) ? (String(summary.dropLast(cutMark.count)), true) : (summary, false)
    }

    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// "server: tool", or the server alone. Nil for a tool that is not an MCP tool.
    static func mcpName(_ tool: String) -> String? {
        guard tool.hasPrefix(mcpPrefix) else { return nil }
        let name = tool.dropFirst(mcpPrefix.count)
        guard let gap = name.range(of: "__") else { return String(name) }
        return "\(name[..<gap.lowerBound]): \(name[gap.upperBound...])"
    }

    /// "MCP" for an MCP tool (its line names the server and the tool), else the tool's own name.
    public static func toolLabel(_ tool: String) -> String {
        tool.hasPrefix(mcpPrefix) ? "MCP" : tool
    }

    private static func text(_ value: Any?) -> String? {
        if let string = value as? String { return string.allSatisfy(\.isWhitespace) ? nil : string }
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number.stringValue
    }
}

/// The hook stdout that answers Claude Code's prompt.
public enum PermissionDecision {
    public static let denyMessage = "Denied from Island."

    /// Nil prints nothing, which leaves the terminal prompt as it is. "Allow for this session" is nil when Claude Code
    /// offered nothing usable: Island never makes up a rule of its own, because a bare Bash rule would allow every command.
    public static func output(for reply: PermissionReply, input: PermissionHookInput) -> String? {
        var decision: [String: Any]
        switch reply {
        case .allow:
            decision = ["behavior": "allow"]
        case .allowSession:
            let permissions = sessionPermissions(input)
            guard !permissions.isEmpty else { return nil }
            decision = ["behavior": "allow", "updatedPermissions": permissions]
        case .deny:
            decision = ["behavior": "deny", "message": denyMessage]
        case .dismiss:
            return nil
        }
        let output = ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": decision] as [String: Any]]
        guard let data = try? JSONSerialization.data(withJSONObject: output, options: [.sortedKeys, .withoutEscapingSlashes])
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func canAllowSession(_ input: PermissionHookInput) -> Bool {
        !sessionPermissions(input).isEmpty
    }

    public static let maxGrantLength = 300
    public static let grantCutMark = " … (cut)"
    /// Rule contents that match everything, as no content does.
    private static let everything: Set<String> = ["", "*", ":*"]
    /// What a rule for a whole tool covers. Claude Code applies an Edit rule to every tool that edits files, and a Read
    /// rule to those that read them.
    private static let everyUse = ["Bash": "every Bash command", "Edit": "every file edit", "Read": "every file read"]

    /// What "Allow for this session" adds, in words, for the card (lead's ruling, 2026-12-22): "Bash: npm run build:*",
    /// "Folder: /tmp/x", "every Bash command", joined with semicolons. Written from the permissions that are sent, so the
    /// card never says less or more than the answer does. Nil when nothing is offered.
    public static func sessionGrant(_ input: PermissionHookInput) -> String? {
        let parts = sessionPermissions(input).flatMap { permission in
            (permission["rules"] as? [[String: String]] ?? []).map(words(for:))
                + (permission["directories"] as? [String] ?? []).map { "Folder: \($0)" }
        }
        guard !parts.isEmpty else { return nil }
        let line = PermissionSummary.oneLine(parts.joined(separator: "; "))
        return line.count > maxGrantLength ? line.prefix(maxGrantLength) + grantCutMark : line
    }

    private static func words(for rule: [String: String]) -> String {
        let tool = rule["toolName"] ?? ""
        let name = PermissionSummary.mcpName(tool) ?? tool
        let content = PermissionSummary.oneLine(rule["ruleContent"] ?? "")
        return everything.contains(content) ? everyUse[tool] ?? "every use of \(name)" : "\(name): \(content)"
    }

    /// Only Claude Code's own allow rules and added folders, each kept to this session so nothing is saved to a
    /// settings file. A mode change, a deny or ask rule and anything that replaces or removes is never sent, nor is a
    /// rule, a folder or a field that `sessionGrant` cannot put into words.
    private static func sessionPermissions(_ input: PermissionHookInput) -> [[String: Any]] {
        input.suggestions.compactMap { suggestion in
            switch suggestion["type"] as? String {
            case "addRules" where suggestion["behavior"] as? String == "allow":
                let rules = (suggestion["rules"] as? [Any] ?? []).compactMap(rule)
                return rules.isEmpty ? nil : ["type": "addRules", "rules": rules, "behavior": "allow", "destination": "session"]
            case "addDirectories":
                let folders = (suggestion["directories"] as? [Any] ?? []).compactMap { $0 as? String }.filter { !$0.isEmpty }
                return folders.isEmpty ? nil : ["type": "addDirectories", "directories": folders, "destination": "session"]
            default:
                return nil
            }
        }
    }

    private static func rule(_ value: Any) -> [String: String]? {
        guard let value = value as? [String: Any], let tool = value["toolName"] as? String, !tool.isEmpty else { return nil }
        switch value["ruleContent"] {
        case nil, is NSNull: return ["toolName": tool]
        case let content as String: return ["toolName": tool, "ruleContent": content]
        default: return nil
        }
    }
}
