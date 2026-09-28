import Foundation

/// Turns Cursor's hook stdin JSON into one inbox line, and installs/removes Island's entries in
/// `~/.cursor/hooks.json`. Cursor sessions are keyed by `conversation_id` (Claude Code's sessions use
/// `session_id`); Island's hook only observes, so `line(fromHookInput:now:)` never affects Cursor's own
/// approval flow, and the caller must always print `{}` regardless of what this returns.
public enum CursorHookCompactor {
    /// Cursor's app bundle id, so `focus(_:)` can bring it forward.
    public static let appBundleID = "com.todesktop.230313mzl4w4u92"

    private static let eventMap: [String: String] = [
        "sessionStart": "cursor.sessionStart",
        "beforeSubmitPrompt": "cursor.prompt",
        "beforeShellExecution": "cursor.pending",
        "beforeMCPExecution": "cursor.pending",
        "afterShellExecution": "cursor.ran",
        "afterMCPExecution": "cursor.ran",
        "postToolUse": "cursor.ran",
        "postToolUseFailure": "cursor.ran",
        "stop": "cursor.stop",
        "sessionEnd": "cursor.sessionEnd",
    ]

    public static func line(fromHookInput data: Data, now: Date) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let hookEvent = object["hook_event_name"] as? String,
              let event = eventMap[hookEvent] else { return nil }
        guard let session = (object["conversation_id"] as? String) ?? (object["session_id"] as? String),
              !session.isEmpty else { return nil }
        let cwd = (object["cwd"] as? String) ?? (object["workspace_roots"] as? [String])?.first ?? ""
        let message = event == "cursor.stop" ? object["status"] as? String : nil
        return AgentHookLine(event: event, session: session, cwd: cwd, message: message, tool: nil,
                             app: appBundleID, time: now).encoded()
    }
}

/// Edits `~/.cursor/hooks.json` so Cursor tells Island about sessions. Schema is
/// `{"version": 1, "hooks": {"<event>": [{"command": "..."}]}}`, flatter than Claude Code's settings.
/// Only ever touches entries tagged with `marker`; everything else, including the `version` Cursor set,
/// is preserved.
public enum CursorHooksInstaller {
    public enum InstallerError: Error, Equatable {
        case unreadableSettings
    }

    public static let marker = "# island-cursor-inbox"
    public static let events = [
        "sessionStart", "beforeSubmitPrompt", "beforeShellExecution", "beforeMCPExecution",
        "afterShellExecution", "afterMCPExecution", "postToolUse", "postToolUseFailure",
        "stop", "sessionEnd",
    ]

    /// Silent and harmless if Island is ever deleted: the guard fails and `|| true` keeps the exit code 0.
    /// Cursor's own approval behavior is unchanged either way, since Island's hook only ever prints `{}`.
    public static func command(executable: String) -> String {
        "[ -x '\(executable)' ] && '\(executable)' --hook-cursor || true \(marker)"
    }

    public static func isInstalled(_ settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { event in
            ((hooks[event] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(marker) == true }
        }
    }

    public static func installing(into settings: [String: Any], command: String) -> [String: Any] {
        var result = removing(from: settings)
        if result["version"] == nil { result["version"] = 1 }
        var hooks = result["hooks"] as? [String: Any] ?? [:]
        for event in events {
            var entries = hooks[event] as? [[String: Any]] ?? []
            entries.append(["command": command])
            hooks[event] = entries
        }
        result["hooks"] = hooks
        return result
    }

    public static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = result["hooks"] as? [String: Any] else { return result }
        for (event, value) in hooks {
            guard let entries = value as? [[String: Any]] else { continue }
            let kept = entries.filter { ($0["command"] as? String)?.contains(marker) != true }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        result["hooks"] = hooks.isEmpty ? nil : hooks
        return result
    }

    /// Reads, backs up (`hooks.json.island-backup-<suffix>`), transforms and atomically rewrites.
    /// Refuses to touch a file it cannot parse.
    public static func update(fileAt url: URL, backupSuffix: String,
                              _ transform: ([String: Any]) -> [String: Any]) throws {
        let fileManager = FileManager.default
        var current: [String: Any] = [:]
        if fileManager.fileExists(atPath: url.path) {
            let data = try Data(contentsOf: url)
            guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw InstallerError.unreadableSettings
            }
            current = object
            try data.write(to: url.appendingPathExtension("island-backup-\(backupSuffix)"))
        } else {
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let output = try JSONSerialization.data(withJSONObject: transform(current),
                                                options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        try output.write(to: url, options: .atomic)
    }
}
