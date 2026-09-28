import Foundation

/// Edits `~/.claude/settings.json` so Claude Code tells Island about sessions.
/// Only ever touches hook entries tagged with `marker`; everything else is preserved byte-for-value.
public enum ClaudeHookInstaller {
    public typealias InstallerError = HookFile.Error

    public static let marker = "# island-agent-inbox"
    public static let events = ["SessionStart", "UserPromptSubmit", "PreToolUse", "Notification", "Stop", "SessionEnd"]

    public static func command(executable: String) -> String {
        HookFile.command(executable: executable, argument: "--hook", marker: marker)
    }

    public static func isInstalled(_ settings: [String: Any]) -> Bool {
        guard let hooks = settings["hooks"] as? [String: Any] else { return false }
        return events.allSatisfy { event in
            ((hooks[event] as? [[String: Any]]) ?? []).contains { group in
                ((group["hooks"] as? [[String: Any]]) ?? []).contains { ($0["command"] as? String)?.contains(marker) == true }
            }
        }
    }

    /// Throws `unreadableSettings` rather than replace a `hooks` value, or one of Island's events, that it
    /// cannot read.
    public static func installing(into settings: [String: Any], command: String) throws -> [String: Any] {
        var result = removing(from: settings)
        var hooks = try HookFile.hooks(in: result)
        for event in events {
            var groups = try HookFile.entries(in: hooks, event: event)
            groups.append(["hooks": [["type": "command", "command": command, "timeout": 5]]])
            hooks[event] = groups
        }
        result["hooks"] = hooks
        return result
    }

    public static func removing(from settings: [String: Any]) -> [String: Any] {
        var result = settings
        guard var hooks = result["hooks"] as? [String: Any] else { return result }
        for (event, value) in hooks {
            guard let groups = value as? [[String: Any]] else { continue }
            let kept: [[String: Any]] = groups.compactMap { group in
                guard let inner = group["hooks"] as? [[String: Any]] else { return group }
                let filtered = inner.filter { ($0["command"] as? String)?.contains(marker) != true }
                if filtered.isEmpty { return nil }
                var copy = group
                copy["hooks"] = filtered
                return copy
            }
            hooks[event] = kept.isEmpty ? nil : kept
        }
        result["hooks"] = hooks.isEmpty ? nil : hooks
        return result
    }

    /// Reads, backs up (`settings.json.island-backup-<suffix>`), transforms and atomically rewrites.
    /// Refuses to touch a file it cannot parse.
    public static func update(settingsAt url: URL, backupSuffix: String,
                              _ transform: ([String: Any]) throws -> [String: Any]) throws {
        try HookFile.update(at: url, backupSuffix: backupSuffix, transform)
    }
}
