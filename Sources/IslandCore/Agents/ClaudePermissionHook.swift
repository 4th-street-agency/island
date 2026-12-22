import Foundation

/// The one `PermissionRequest` entry in `~/.claude/settings.json` that lets the island answer Claude Code's prompts
/// (Isaac 2026-12-21: "build the agent approve and deny"). Only ever touches entries tagged with `marker`, which
/// must not contain the inbox marker, so neither installer removes the other's entry.
public enum ClaudePermissionHook {
    public static let marker = "# island-agent-permission"
    public static let event = "PermissionRequest"
    /// Seconds Claude Code lets the hook wait for an answer.
    public static let timeout = 600

    public static func command(executable: String) -> String {
        HookFile.command(executable: executable, argument: "--permission", marker: marker)
    }

    /// Whether the entry runs this copy of Island. One left by a copy that was moved or deleted reads as off: its prompts
    /// never reach this one, and turning the switch on replaces it.
    public static func isInstalled(_ settings: [String: Any], executable: String) -> Bool {
        let groups = (settings["hooks"] as? [String: Any])?[event] as? [[String: Any]] ?? []
        return groups.contains { group in
            ((group["hooks"] as? [[String: Any]]) ?? []).contains { $0["command"] as? String == command(executable: executable) }
        }
    }

    /// Throws `unreadableSettings` rather than replace a `hooks` or `PermissionRequest` value it cannot read.
    public static func installing(into settings: [String: Any], command: String) throws -> [String: Any] {
        var result = removing(from: settings)
        var hooks = try HookFile.hooks(in: result)
        var groups = try HookFile.entries(in: hooks, event: event)
        groups.append(["hooks": [["type": "command", "command": command, "timeout": timeout]]])
        hooks[event] = groups
        result["hooks"] = hooks
        return result
    }

    public static func removing(from settings: [String: Any]) -> [String: Any] {
        ClaudeHookInstaller.removing(from: settings, marker: marker)
    }

    /// For connecting Claude Code: a hand edited `PermissionRequest` value never makes connecting fail. The switch
    /// then reads off, and turning it on reports the error.
    public static func installingIfReadable(into settings: [String: Any], command: String) -> [String: Any] {
        (try? installing(into: settings, command: command)) ?? settings
    }
}
