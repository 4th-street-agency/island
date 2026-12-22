import Foundation
import Testing
@testable import IslandCore

@Suite struct ClaudeHookInstallerTests {
    let command = ClaudeHookInstaller.command(executable: "/Applications/Island.app/Contents/MacOS/Island")
    let notchView: [String: Any] = [
        "hooks": ["Notification": [["hooks": [["type": "command", "command": "echo hi # notchview-agent-inbox"]]]]],
        "tui": "fullscreen",
    ]

    func groups(_ settings: [String: Any], _ event: String) -> [[String: Any]] {
        ((settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    @Test func commandIsGuardedAndTagged() {
        #expect(command == "[ -x '/Applications/Island.app/Contents/MacOS/Island' ] && '/Applications/Island.app/Contents/MacOS/Island' --hook || true # island-agent-inbox")
    }

    @Test func installAddsOneGroupPerEventAndKeepsEverythingElse() throws {
        let result = try ClaudeHookInstaller.installing(into: notchView, command: command)
        for event in ClaudeHookInstaller.events {
            let commands = groups(result, event).flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
            #expect(commands.contains(command))
        }
        #expect(groups(result, "Notification").count == 2)
        #expect(result["tui"] as? String == "fullscreen")
        #expect(ClaudeHookInstaller.isInstalled(result))
        #expect(!ClaudeHookInstaller.isInstalled(notchView))
    }

    @Test func installingTwiceDoesNotDuplicate() throws {
        let twice = try ClaudeHookInstaller.installing(into: ClaudeHookInstaller.installing(into: notchView, command: command), command: command)
        #expect(groups(twice, "Notification").count == 2)
        #expect(groups(twice, "Stop").count == 1)
    }

    @Test func removingRestoresTheOriginalExactly() throws {
        let restored = try ClaudeHookInstaller.removing(from: ClaudeHookInstaller.installing(into: notchView, command: command))
        #expect(NSDictionary(dictionary: restored).isEqual(to: notchView))
    }

    @Test func removingFromSettingsWithoutHooksIsANoOp() {
        let plain: [String: Any] = ["tui": "fullscreen"]
        #expect(NSDictionary(dictionary: ClaudeHookInstaller.removing(from: plain)).isEqual(to: plain))
    }

    @Test func updateBacksUpThenWrites() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.json")
        let original = try JSONSerialization.data(withJSONObject: notchView)
        try original.write(to: url)

        try ClaudeHookInstaller.update(settingsAt: url, backupSuffix: "test") {
            try ClaudeHookInstaller.installing(into: $0, command: command)
        }

        let backup = url.appendingPathExtension("island-backup-test")
        #expect(try Data(contentsOf: backup) == original)
        let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(ClaudeHookInstaller.isInstalled(written))
    }

    @Test func updateRefusesUnreadableSettingsAndLeavesThemAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.json")
        try Data("not json {".utf8).write(to: url)
        #expect(throws: ClaudeHookInstaller.InstallerError.unreadableSettings) {
            try ClaudeHookInstaller.update(settingsAt: url, backupSuffix: "test") { $0 }
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == "not json {")
    }

    @Test func installRefusesHookValuesItCannotReadAndChangesNothing() throws {
        let oddEvent: [String: Any] = ["hooks": ["PreToolUse": [
            ["hooks": [["type": "command", "command": "~/bin/guard.sh"]]], "not an object",
        ]]]
        #expect(throws: ClaudeHookInstaller.InstallerError.unreadableSettings) {
            _ = try ClaudeHookInstaller.installing(into: oddEvent, command: command)
        }
        #expect(throws: ClaudeHookInstaller.InstallerError.unreadableSettings) {
            _ = try ClaudeHookInstaller.installing(into: ["hooks": "hand edited"], command: command)
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("settings.json")
        let original = try JSONSerialization.data(withJSONObject: oddEvent)
        try original.write(to: url)
        #expect(throws: ClaudeHookInstaller.InstallerError.unreadableSettings) {
            try ClaudeHookInstaller.update(settingsAt: url, backupSuffix: "test") {
                try ClaudeHookInstaller.installing(into: $0, command: command)
            }
        }
        #expect(try Data(contentsOf: url) == original)
    }

    @Test func updateCreatesAMissingFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("hooks-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("sub/settings.json")
        try ClaudeHookInstaller.update(settingsAt: url, backupSuffix: "test") {
            try ClaudeHookInstaller.installing(into: $0, command: command)
        }
        #expect(FileManager.default.fileExists(atPath: url.path))
    }

    @Test func postToolUseIsInstalled() throws {
        let result = try ClaudeHookInstaller.installing(into: notchView, command: command)
        let commands = groups(result, "PostToolUse").flatMap { ($0["hooks"] as? [[String: Any]]) ?? [] }.compactMap { $0["command"] as? String }
        #expect(commands == [command])
    }

    @Test func anInstallFromBeforePostToolUseStillCountsAsConnected() throws {
        var result = try ClaudeHookInstaller.installing(into: notchView, command: command)
        var hooks = try #require(result["hooks"] as? [String: Any])
        hooks["PostToolUse"] = nil
        result["hooks"] = hooks
        #expect(ClaudeHookInstaller.isInstalled(result))
    }
}
