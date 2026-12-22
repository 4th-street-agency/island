import Foundation
import Testing
@testable import IslandCore

/// The tagged `PermissionRequest` entry (Isaac 2026-12-21: "approved, go with socket option"). Dictionaries only:
/// never the real `~/.claude/settings.json`.
@Suite struct ClaudePermissionHookTests {
    let executable = "/Applications/Island.app/Contents/MacOS/Island"
    var command: String { ClaudePermissionHook.command(executable: executable) }
    var inboxCommand: String { ClaudeHookInstaller.command(executable: executable) }
    let notchView: [String: Any] = [
        "hooks": [
            "Notification": [["hooks": [["type": "command", "command": "echo hi # notchview-agent-inbox"]]]],
            "PermissionRequest": [["matcher": "Bash", "hooks": [["type": "command", "command": "~/bin/guard.sh"]]]],
        ],
        "tui": "fullscreen",
    ]

    func groups(_ settings: [String: Any], _ event: String) -> [[String: Any]] {
        ((settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    @Test func commandIsGuardedAndTagged() {
        #expect(command == "[ -x '/Applications/Island.app/Contents/MacOS/Island' ] && '/Applications/Island.app/Contents/MacOS/Island' --permission || true # island-agent-permission")
        #expect(!command.contains(ClaudeHookInstaller.marker))
    }

    @Test func installAddsOneEntryWithATenMinuteTimeout() throws {
        let result = try ClaudePermissionHook.installing(into: notchView, command: command)
        let installed = groups(result, "PermissionRequest")
        #expect(installed.count == 2)
        let inner = try #require(installed.last?["hooks"] as? [[String: Any]])
        #expect(inner.count == 1)
        #expect(inner[0]["type"] as? String == "command")
        #expect(inner[0]["command"] as? String == command)
        #expect(inner[0]["timeout"] as? Int == 600)
        #expect(NSDictionary(dictionary: installed[0]).isEqual(to: groups(notchView, "PermissionRequest")[0]))
        #expect(groups(result, "Notification").count == 1)
        #expect(result["tui"] as? String == "fullscreen")
        #expect(ClaudePermissionHook.isInstalled(result, executable: executable))
        #expect(!ClaudePermissionHook.isInstalled(notchView, executable: executable))
    }

    @Test func anEntryForAnotherCopyOfIslandReadsAsOff() throws {
        let moved = "/Users/x/Downloads/Island.app/Contents/MacOS/Island"
        let old = try ClaudePermissionHook.installing(into: notchView, command: ClaudePermissionHook.command(executable: moved))
        #expect(!ClaudePermissionHook.isInstalled(old, executable: executable))
        #expect(ClaudePermissionHook.isInstalled(old, executable: moved))
        // Turning the switch on replaces it, so only this copy is left.
        let fixed = try ClaudePermissionHook.installing(into: old, command: command)
        #expect(ClaudePermissionHook.isInstalled(fixed, executable: executable))
        #expect(!ClaudePermissionHook.isInstalled(fixed, executable: moved))
        #expect(groups(fixed, "PermissionRequest").count == 2)
    }

    @Test func installingTwiceDoesNotDuplicate() throws {
        let twice = try ClaudePermissionHook.installing(
            into: ClaudePermissionHook.installing(into: notchView, command: command), command: command)
        #expect(groups(twice, "PermissionRequest").count == 2)
    }

    @Test func removingRestoresTheOriginalExactly() throws {
        let restored = ClaudePermissionHook.removing(
            from: try ClaudePermissionHook.installing(into: notchView, command: command))
        #expect(NSDictionary(dictionary: restored).isEqual(to: notchView))
    }

    @Test func inboxRemovalLeavesThePermissionHookAlone() throws {
        let both = try ClaudePermissionHook.installing(
            into: ClaudeHookInstaller.installing(into: notchView, command: inboxCommand), command: command)
        let result = ClaudeHookInstaller.removing(from: both)
        #expect(ClaudePermissionHook.isInstalled(result, executable: executable))
        #expect(!ClaudeHookInstaller.isInstalled(result))
    }

    @Test func permissionRemovalLeavesTheInboxHooksAlone() throws {
        let both = try ClaudePermissionHook.installing(
            into: ClaudeHookInstaller.installing(into: notchView, command: inboxCommand), command: command)
        let result = ClaudePermissionHook.removing(from: both)
        #expect(ClaudeHookInstaller.isInstalled(result))
        #expect(!ClaudePermissionHook.isInstalled(result, executable: executable))
    }

    @Test func removingThePermissionHookKeepsTheInboxPostToolUse() throws {
        let both = try ClaudePermissionHook.installing(
            into: ClaudeHookInstaller.installing(into: notchView, command: inboxCommand), command: command)
        let kept = groups(ClaudePermissionHook.removing(from: both), "PostToolUse")
        #expect(kept.count == 1)
        #expect((kept.first?["hooks"] as? [[String: Any]])?.first?["command"] as? String == inboxCommand)
    }

    @Test func installingIfReadableInstallsIntoReadableSettings() throws {
        let result = ClaudePermissionHook.installingIfReadable(into: notchView, command: command)
        #expect(ClaudePermissionHook.isInstalled(result, executable: executable))
        #expect(NSDictionary(dictionary: result)
            .isEqual(to: try ClaudePermissionHook.installing(into: notchView, command: command)))
    }

    @Test func installRefusesAPermissionRequestValueItCannotRead() {
        #expect(throws: HookFile.Error.unreadableSettings) {
            _ = try ClaudePermissionHook.installing(into: ["hooks": ["PermissionRequest": "hand edited"]], command: command)
        }
    }

    @Test func connectSurvivesAnUnreadablePermissionRequest() {
        let odd: [String: Any] = ["hooks": ["PermissionRequest": "hand edited"]]
        let result = ClaudePermissionHook.installingIfReadable(into: odd, command: command)
        #expect(NSDictionary(dictionary: result).isEqual(to: odd))
    }
}
