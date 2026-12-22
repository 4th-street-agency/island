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

    public init(id: String, session: String, cwd: String, tool: String, summary: String, app: String?, time: Date,
                canAllowSession: Bool) {
        self.id = id
        self.session = session
        self.cwd = cwd
        self.tool = tool
        self.summary = summary
        self.app = app
        self.time = time
        self.canAllowSession = canAllowSession
    }

    public static func make(from input: PermissionHookInput, id: String, environment: [String: String],
                            now: Date) -> PermissionWireRequest {
        PermissionWireRequest(id: id, session: input.session, cwd: input.cwd, tool: input.tool,
                              summary: PermissionSummary.line(tool: input.tool, input: input.input),
                              app: AgentHookCompactor.app(environment: environment), time: now,
                              canAllowSession: PermissionDecision.canAllowSession(input))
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

    private static let mcpPrefix = "mcp__"
    private static let onlyKey = ["Bash": "command", "Edit": "file_path", "Write": "file_path"]
    private static let preferredKeys = ["file_path", "notebook_path", "path", "url", "pattern", "query", "prompt",
                                        "description", "command"]

    /// Bash is its command, Edit and Write the file path, an MCP tool "server: tool". Without that value those stay
    /// blank, because a description or the file's text could pass for what is being approved. Anything else is the
    /// first number or string that is not blank under `preferredKeys`, then under the other keys in alphabetical order:
    /// Foundation's JSON objects keep no key order, so "first input value" needs a fixed rule. Whitespace and newlines
    /// collapse to single spaces, and past `maxLength` the middle is cut, so the start and the end both stay readable.
    public static func line(tool: String, input: [String: Any]) -> String {
        let raw: String
        if tool.hasPrefix(mcpPrefix) {
            let name = tool.dropFirst(mcpPrefix.count)
            if let gap = name.range(of: "__") {
                raw = "\(name[..<gap.lowerBound]): \(name[gap.upperBound...])"
            } else {
                raw = String(name)
            }
        } else if let key = onlyKey[tool] {
            raw = text(input[key]) ?? ""
        } else {
            raw = (preferredKeys + input.keys.sorted()).lazy.compactMap { text(input[$0]) }.first ?? ""
        }
        let line = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard line.count > maxLength else { return line }
        return line.prefix(maxLength / 2 - 1) + "…" + line.suffix(maxLength / 2)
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

    /// Only Claude Code's own allow rules and added folders, each kept to this session so nothing is saved to a
    /// settings file. A mode change, a deny or ask rule and anything that replaces or removes is never sent.
    private static func sessionPermissions(_ input: PermissionHookInput) -> [[String: Any]] {
        input.suggestions.compactMap { suggestion in
            let added: Any?
            switch suggestion["type"] as? String {
            case "addRules" where suggestion["behavior"] as? String == "allow": added = suggestion["rules"]
            case "addDirectories": added = suggestion["directories"]
            default: return nil
            }
            guard let added = added as? [Any], !added.isEmpty else { return nil }
            var kept = suggestion
            kept["destination"] = "session"
            return kept
        }
    }
}
