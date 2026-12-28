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

    /// These are answered with choices or feedback on Claude Code's own card, which a plain yes would skip (the spec leaves
    /// questions and plan approval out).
    private static let answeredInClaudeCode: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    /// Whether the hook asks Island at all. Not in a session nobody is at (`claude -p`, the SDK): Claude Code waits for the
    /// whole hook there before it denies the call, and says so with "0" in this variable (measured on 2.1.356,
    /// 2026-12-22). An older version does not set it.
    public func wantsCard(environment: [String: String]) -> Bool {
        !Self.answeredInClaudeCode.contains(tool) && environment["CLAUDE_CODE_SESSION_ATTENDED"] != "0"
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
    /// True when the tool's input holds more than `summary` shows (`PermissionSummary.leavesOut`), else absent.
    public var leavesOut: Bool?
    /// True when a `Write` has no text to write (`PermissionSummary.emptiesFile`), else absent.
    public var emptiesFile: Bool?

    public init(id: String, session: String, cwd: String, tool: String, summary: String, app: String?, time: Date,
                canAllowSession: Bool, sessionGrant: String? = nil, leavesOut: Bool? = nil, emptiesFile: Bool? = nil) {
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

    public static func make(from input: PermissionHookInput, id: String, environment: [String: String],
                            now: Date) -> PermissionWireRequest {
        PermissionWireRequest(id: id, session: input.session, cwd: input.cwd, tool: input.tool,
                              summary: PermissionSummary.line(tool: input.tool, input: input.input),
                              app: AgentHookCompactor.app(environment: environment), time: now,
                              canAllowSession: PermissionDecision.canAllowSession(input),
                              sessionGrant: PermissionDecision.sessionGrant(input),
                              leavesOut: PermissionSummary.leavesOut(tool: input.tool, input: input.input) ? true : nil,
                              emptiesFile: PermissionSummary.emptiesFile(tool: input.tool, input: input.input) ? true : nil)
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
    public static let cutMark = " … (cut, see Claude Code)"

    private static let mcpPrefix = "mcp__"
    private static let onlyKey = ["Bash": "command", "Edit": "file_path", "Write": "file_path"]
    private static let preferredKeys = ["file_path", "notebook_path", "path", "url", "pattern", "query", "prompt"]

    /// A command is always shown, whatever the tool: it is what runs (audit of 2026-12-22: Monitor showed its description
    /// instead). An MCP tool is "server: tool", with its command after it when it has one. Without a command, Edit and
    /// Write are the file path, and stay blank without it, as Bash does. Anything else is the first number or string that
    /// is not blank under `preferredKeys`, then under the other keys in alphabetical order: Foundation's JSON objects keep
    /// no key order, so "first input value" needs a fixed rule. A description is only Claude's word for the call, so it
    /// is shown only when the input holds nothing else. The text is made `visible`, and past `maxLength` the middle is
    /// cut, so the start and the end both stay readable, and `cutMark` follows.
    public static func line(tool: String, input: [String: Any]) -> String {
        let line = visible(shown(tool: tool, input: input).text)
        guard line.count > maxLength else { return line }
        return line.prefix(maxLength / 2 - 1) + "…" + line.suffix(maxLength / 2) + cutMark
    }

    /// Whether the input holds more than `line` shows: an edit's text, an MCP tool's arguments, a fetch's prompt, or a
    /// command that only a description stands for. A cut is not counted, `cutMark` tells that. Blank values are not
    /// counted, except as the text to write: that clears what was there. Bash's description, timeout and background flag
    /// never change which command runs, so they are not counted, but a command outside the sandbox is.
    public static func leavesOut(tool: String, input: [String: Any]) -> Bool {
        let shown = shown(tool: tool, input: input)
        if shown.text.isEmpty { return !input.isEmpty }
        if shown.key == descriptionKey { return true }
        return input.contains { key, value in
            if key == shown.key { return false }
            if isBlank(value) { return writtenKeys.contains(key) }
            return tool != "Bash" || !(bashAsides.contains(key) || key == sandboxOffKey && value as? Bool == false)
        }
    }

    /// A `Write` whose text is empty or only white space.
    public static func emptiesFile(tool: String, input: [String: Any]) -> Bool {
        tool == "Write" && input["content"].map(isBlank) == true
    }

    private static let commandKey = "command"
    private static let descriptionKey = "description"
    private static let sandboxOffKey = "dangerouslyDisableSandbox"
    private static let writtenKeys: Set<String> = ["content", "new_string", "new_source"]
    private static let bashAsides: Set<String> = [descriptionKey, "timeout", "run_in_background"]

    /// What `line` shows, and the input key it came from. An MCP tool's name comes from no key.
    private static func shown(tool: String, input: [String: Any]) -> (text: String, key: String?) {
        let command = text(input[commandKey])
        if let name = mcpName(tool) { return command.map { ("\(name): \($0)", commandKey) } ?? (name, nil) }
        if let command { return (command, commandKey) }
        let keys = onlyKey[tool].map { [$0] } ?? preferredKeys + input.keys.filter { $0 != descriptionKey }.sorted()
        if let found = keys.lazy.compactMap({ key in text(input[key]).map { ($0, key) } }).first { return found }
        guard onlyKey[tool] == nil, input.allSatisfy({ $0.key == descriptionKey || isBlank($0.value) }),
              let description = text(input[descriptionKey]) else { return ("", nil) }
        return (description, descriptionKey)
    }

    private static func isBlank(_ value: Any) -> Bool {
        switch value {
        case is NSNull: return true
        case let text as String: return text.allSatisfy(\.isWhitespace)
        case let list as [Any]: return list.isEmpty
        case let object as [String: Any]: return object.isEmpty
        default: return false
        }
    }

    /// Text from a request as one line that hides nothing (lead's ruling, 2026-12-22). A run of white space with a line
    /// break in it becomes " ⏎ ", so a command after a comment line never reads as part of the comment; any other run
    /// is one space. A control character, one with no shape of its own (zero width characters, fillers), one that draws
    /// nothing and one that turns the text's direction becomes "�". The joiners and selectors inside an emoji stay.
    /// Hebrew and Arabic letters stay too, and turn the text around them: `leftToRight` keeps that in order on the card.
    static func visible(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var result = String.UnicodeScalarView()
        var index = 0
        while index < scalars.count {
            let scalar = scalars[index]
            if scalar.properties.isWhitespace {
                let start = index
                while index < scalars.count, scalars[index].properties.isWhitespace { index += 1 }
                guard !result.isEmpty, index < scalars.count else { continue }
                let breaks = scalars[start..<index].contains { lineBreaks.contains($0) }
                result.append(contentsOf: (breaks ? " ⏎ " : " ").unicodeScalars)
                continue
            }
            result.append(isHidden(scalar) && !isInsideEmoji(scalars, index) ? "�" : scalar)
            index += 1
        }
        return String(result)
    }

    private static let lineBreaks: Set<Unicode.Scalar> = ["\n", "\u{0B}", "\u{0C}", "\r", "\u{85}", "\u{2028}", "\u{2029}"]

    /// U+2800 (a blank braille cell), U+FFFC and most private use characters draw nothing on macOS 27 (measured
    /// 2026-12-22). Apple's logo, U+F8FF, is the one private use character with a shape people know.
    private static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        if (0x21...0x7E).contains(scalar.value) { return false }
        return scalar.properties.generalCategory == .control || scalar.properties.isDefaultIgnorableCodePoint
            || (0xFFF9...0xFFFC).contains(scalar.value) || scalar.value == 0x2800
            || (scalar.properties.generalCategory == .privateUse && scalar.value != 0xF8FF)
    }

    private static let rightToLeft: [ClosedRange<UInt32>] = [0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF,
                                                             0x10800...0x10FFF, 0x1E800...0x1EFFF]

    /// `visible` text for the card, with each run of right to left letters isolated, so "א && ב" reads in the order it
    /// runs and not the other way round. Only for drawing: `visible` never lets these marks in from a request.
    public static func leftToRight(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var inside = false
        for scalar in text.unicodeScalars {
            let turns = rightToLeft.contains { $0.contains(scalar.value) }
            if turns != inside { result.append(turns ? "\u{2067}" : "\u{2069}") }
            inside = turns
            result.append(scalar)
        }
        if inside { result.append("\u{2069}") }
        return String(result)
    }

    /// A joiner between two emoji, or the selector that draws the emoji (or the keycap) before it in color.
    private static func isInsideEmoji(_ scalars: [Unicode.Scalar], _ index: Int) -> Bool {
        func isEmoji(_ index: Int) -> Bool {
            scalars.indices.contains(index) && scalars[index].value > 0x7F && scalars[index].properties.isEmoji
        }
        switch scalars[index].value {
        case 0x200D:
            let before = index > 0 && scalars[index - 1].value == 0xFE0F ? index - 2 : index - 1
            return isEmoji(before) && isEmoji(index + 1)
        case 0xFE0F:
            return isEmoji(index - 1) || (scalars.indices.contains(index + 1) && scalars[index + 1].value == 0x20E3)
        default:
            return false
        }
    }

    /// A summary without its `cutMark`, and whether it had one. The card draws the mark on a line of its own, where
    /// fitting the text to the card cannot hide it.
    public static func parts(of summary: String) -> (text: String, isCut: Bool) {
        summary.hasSuffix(cutMark) ? (String(summary.dropLast(cutMark.count)), true) : (summary, false)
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
        tool.hasPrefix(mcpPrefix) ? "MCP" : visible(tool)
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
    /// offered nothing usable (Island never makes up a rule of its own, because a bare Bash rule would allow every command) or
    /// more than the card can show.
    public static func output(for reply: PermissionReply, input: PermissionHookInput) -> String? {
        var decision: [String: Any]
        switch reply {
        case .allow:
            decision = ["behavior": "allow"]
        case .allowSession:
            guard let offer = sessionOffer(input) else { return nil }
            decision = ["behavior": "allow", "updatedPermissions": offer.permissions]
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
        sessionOffer(input) != nil
    }

    /// The longest description of an offer the card can show in full on every surface, in UTF-8 bytes, because wider
    /// characters take more of them.
    public static let maxGrantLength = 100
    /// Rule contents that match everything, as no content does.
    private static let everything: Set<String> = ["", "*", ":*"]

    /// What "Allow for this session" adds, in words, for the card (lead's ruling, 2026-12-22): "Bash: npm run build:*",
    /// "Folder: /tmp/x", "every Bash command", joined with semicolons. Nil when nothing is offered.
    public static func sessionGrant(_ input: PermissionHookInput) -> String? {
        sessionOffer(input)?.words
    }

    static func fits(_ grant: String) -> Bool {
        grant.utf8.count <= maxGrantLength && grant.contains { !$0.isWhitespace }
    }

    /// What is sent and the words for it, always together: the button, the card's line and the answer all come from here.
    /// Nil when the words do not fit, so a rule the card did not show is never sent (audit of 2026-12-22).
    private static func sessionOffer(_ input: PermissionHookInput) -> (permissions: [[String: Any]], words: String)? {
        let permissions = sessionPermissions(input)
        let words = permissions.flatMap { permission in
            (permission["rules"] as? [[String: String]] ?? []).map(words(for:))
                + (permission["directories"] as? [String] ?? []).map { "Folder: \($0)" }
        }.map(PermissionSummary.visible).joined(separator: "; ")
        return permissions.isEmpty || !fits(words) ? nil : (permissions, words)
    }

    private static func words(for rule: [String: String]) -> String {
        let tool = rule["toolName"] ?? ""
        let name = PermissionSummary.mcpName(tool) ?? tool
        let content = (rule["ruleContent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard everything.contains(content) else { return "\(name): \(content)" }
        return tool == "Bash" ? "every Bash command" : "every use of \(name)"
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
