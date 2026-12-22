import Foundation

/// One Claude Code hook event, compacted to what Island needs. One JSON object per inbox line.
public struct AgentHookLine: Codable, Equatable, Sendable {
    public var event: String
    public var session: String
    public var cwd: String
    public var message: String?
    public var tool: String?
    /// Bundle id of the app the session runs in (Terminal, iTerm, Cursor...), when known.
    public var app: String?
    public var time: Date
    /// Claude Code's `notification_type` on a `Notification` hook (`permission_prompt`, `idle_prompt`,
    /// `auth_success`, `elicitation_dialog`). Absent on older lines and on older Claude Code versions.
    public var notificationType: String?

    public init(event: String, session: String, cwd: String, message: String?, tool: String?, app: String?, time: Date,
                notificationType: String? = nil) {
        self.event = event
        self.session = session
        self.cwd = cwd
        self.message = message
        self.tool = tool
        self.app = app
        self.time = time
        self.notificationType = notificationType
    }

    public func encoded() -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    public static func decode(_ data: Data) -> AgentHookLine? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(AgentHookLine.self, from: data)
    }
}

public enum AgentHookCompactor {
    private static let terminalApps = [
        "Apple_Terminal": "com.apple.Terminal", "iTerm.app": "com.googlecode.iterm2",
        "vscode": "com.microsoft.VSCode", "WarpTerminal": "dev.warp.Warp-Stable", "ghostty": "com.mitchellh.ghostty",
    ]

    public static let claudeDesktop = "com.anthropic.claudefordesktop"

    /// Bundle id of the app a hook's session runs in, when its environment says.
    public static func app(environment: [String: String]) -> String? {
        environment["__CFBundleIdentifier"] ?? environment["TERM_PROGRAM"].flatMap { terminalApps[$0] }
            ?? (environment["CLAUDE_CODE_ENTRYPOINT"] == "claude-desktop" ? claudeDesktop : nil)
    }

    /// Turns Claude Code's hook stdin JSON into one inbox line. Nil when it is not a usable hook event.
    public static func line(fromHookInput data: Data, environment: [String: String], now: Date) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let event = object["hook_event_name"] as? String,
              let session = object["session_id"] as? String else { return nil }
        return AgentHookLine(event: event, session: session, cwd: object["cwd"] as? String ?? "",
                             message: object["message"] as? String, tool: object["tool_name"] as? String,
                             app: app(environment: environment), time: now,
                             notificationType: object["notification_type"] as? String).encoded()
    }
}

/// Tails the inbox file, returning only lines that are complete and new since the last read.
public final class AgentInboxReader {
    public let url: URL
    private var offset: UInt64 = 0
    private var partial = Data()

    public init(url: URL) {
        self.url = url
    }

    public func readNew() -> [AgentHookLine] {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        let size = (try? handle.seekToEnd()) ?? 0
        if size < offset {
            offset = 0
            partial.removeAll()
        }
        try? handle.seek(toOffset: offset)
        let data = (try? handle.readToEnd()) ?? Data()
        offset += UInt64(data.count)
        partial.append(data)

        var lines: [AgentHookLine] = []
        while let newline = partial.firstIndex(of: 0x0A) {
            let lineData = Data(partial[partial.startIndex..<newline])
            partial.removeSubrange(partial.startIndex...newline)
            if let line = AgentHookLine.decode(lineData) { lines.append(line) }
        }
        return lines
    }

    /// Keeps the inbox small: past `maxBytes`, only the newest `keepBytes` of whole lines survive.
    public static func trim(url: URL, maxBytes: Int = 512_000, keepBytes: Int = 128_000) {
        guard let data = try? Data(contentsOf: url), data.count > maxBytes else { return }
        var tail = Data(data.suffix(keepBytes))
        if let firstNewline = tail.firstIndex(of: 0x0A) {
            tail.removeSubrange(tail.startIndex...firstNewline)
        }
        try? tail.write(to: url, options: .atomic)
    }
}
