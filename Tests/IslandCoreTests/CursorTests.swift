import Foundation
import Testing
@testable import IslandCore

@Suite struct CursorHookCompactorTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func decoded(_ hookEvent: String, extra: [String: Any] = [:]) -> AgentHookLine? {
        var object: [String: Any] = ["hook_event_name": hookEvent]
        object.merge(extra) { _, new in new }
        let data = try! JSONSerialization.data(withJSONObject: object)
        guard let line = CursorHookCompactor.line(fromHookInput: data, now: now) else { return nil }
        return AgentHookLine.decode(Data(line.utf8))
    }

    @Test func mapsEachHookEventToACursorPrefixedEvent() throws {
        #expect(decoded("sessionStart", extra: ["conversation_id": "c1"])?.event == "cursor.sessionStart")
        #expect(decoded("beforeSubmitPrompt", extra: ["conversation_id": "c1"])?.event == "cursor.prompt")
        #expect(decoded("beforeShellExecution", extra: ["conversation_id": "c1"])?.event == "cursor.pending")
        #expect(decoded("beforeMCPExecution", extra: ["conversation_id": "c1"])?.event == "cursor.pending")
        #expect(decoded("afterShellExecution", extra: ["conversation_id": "c1"])?.event == "cursor.ran")
        #expect(decoded("afterMCPExecution", extra: ["conversation_id": "c1"])?.event == "cursor.ran")
        #expect(decoded("postToolUse", extra: ["conversation_id": "c1"])?.event == "cursor.ran")
        #expect(decoded("postToolUseFailure", extra: ["conversation_id": "c1"])?.event == "cursor.ran")
        #expect(decoded("stop", extra: ["conversation_id": "c1"])?.event == "cursor.stop")
        #expect(decoded("sessionEnd", extra: ["conversation_id": "c1"])?.event == "cursor.sessionEnd")
    }

    @Test func otherEventsReturnNil() {
        #expect(decoded("beforeReadFile", extra: ["conversation_id": "c1"]) == nil)
        #expect(decoded("unknownEvent") == nil)
    }

    @Test func sessionIsConversationIDWithSessionIDFallback() throws {
        let withConversation = try #require(decoded("sessionStart", extra: ["conversation_id": "cur-1", "session_id": "sess-1"]))
        #expect(withConversation.session == "cur-1")
        let fallback = try #require(decoded("sessionStart", extra: ["session_id": "sess-1"]))
        #expect(fallback.session == "sess-1")
    }

    @Test func missingSessionReturnsNil() {
        #expect(decoded("sessionStart") == nil)
    }

    @Test func cwdFallsBackToFirstWorkspaceRoot() throws {
        let withCWD = try #require(decoded("sessionStart", extra: ["conversation_id": "c1", "cwd": "/a", "workspace_roots": ["/b"]]))
        #expect(withCWD.cwd == "/a")
        let fallback = try #require(decoded("sessionStart", extra: ["conversation_id": "c1", "workspace_roots": ["/b", "/c"]]))
        #expect(fallback.cwd == "/b")
        let neither = try #require(decoded("sessionStart", extra: ["conversation_id": "c1"]))
        #expect(neither.cwd == "")
    }

    @Test func stopCarriesTheStatusAsMessage() throws {
        let line = try #require(decoded("stop", extra: ["conversation_id": "c1", "status": "error"]))
        #expect(line.message == "error")
    }

    @Test func appIsAlwaysTheCursorBundleID() throws {
        let line = try #require(decoded("sessionStart", extra: ["conversation_id": "c1"]))
        #expect(line.app == "com.todesktop.230313mzl4w4u92")
    }

    @Test func garbageInputReturnsNil() {
        #expect(CursorHookCompactor.line(fromHookInput: Data("not json".utf8), now: now) == nil)
    }
}

@Suite struct CursorHooksInstallerTests {
    let command = CursorHooksInstaller.command(executable: "/Applications/Island.app/Contents/MacOS/Island")
    let existing: [String: Any] = [
        "version": 1,
        "hooks": ["stop": [["command": "echo hi # some-other-tool"]]],
    ]

    func entries(_ settings: [String: Any], _ event: String) -> [[String: Any]] {
        ((settings["hooks"] as? [String: Any])?[event] as? [[String: Any]]) ?? []
    }

    @Test func commandIsGuardedAndTagged() {
        #expect(command == "[ -x '/Applications/Island.app/Contents/MacOS/Island' ] && '/Applications/Island.app/Contents/MacOS/Island' --hook-cursor || true # island-cursor-inbox")
    }

    @Test func installAddsOneEntryPerEventAndKeepsAnUnrelatedExistingHook() throws {
        let result = try CursorHooksInstaller.installing(into: existing, command: command)
        for event in CursorHooksInstaller.events {
            let commands = entries(result, event).compactMap { $0["command"] as? String }
            #expect(commands.contains(command))
        }
        #expect(entries(result, "stop").count == 2)
        #expect(entries(result, "stop").contains { ($0["command"] as? String) == "echo hi # some-other-tool" })
        #expect(CursorHooksInstaller.isInstalled(result))
        #expect(!CursorHooksInstaller.isInstalled(existing))
    }

    @Test func installAddsVersionOneWhenMissing() throws {
        let result = try CursorHooksInstaller.installing(into: [:], command: command)
        #expect(result["version"] as? Int == 1)
    }

    @Test func installNeverChangesAnExistingVersion() throws {
        let result = try CursorHooksInstaller.installing(into: ["version": 3], command: command)
        #expect(result["version"] as? Int == 3)
    }

    @Test func installingTwiceDoesNotDuplicate() throws {
        let twice = try CursorHooksInstaller.installing(into: CursorHooksInstaller.installing(into: existing, command: command), command: command)
        #expect(entries(twice, "sessionStart").count == 1)
        #expect(entries(twice, "stop").count == 2)
    }

    @Test func removingRestoresTheOriginalExactly() throws {
        let restored = try CursorHooksInstaller.removing(from: CursorHooksInstaller.installing(into: existing, command: command))
        #expect(NSDictionary(dictionary: restored).isEqual(to: existing))
    }

    @Test func removingFromSettingsWithoutHooksIsANoOp() {
        let plain: [String: Any] = ["version": 1]
        #expect(NSDictionary(dictionary: CursorHooksInstaller.removing(from: plain)).isEqual(to: plain))
    }

    @Test func updateBacksUpThenWrites() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cursor-hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hooks.json")
        let original = try JSONSerialization.data(withJSONObject: existing)
        try original.write(to: url)

        try CursorHooksInstaller.update(fileAt: url, backupSuffix: "test") {
            try CursorHooksInstaller.installing(into: $0, command: command)
        }

        let backup = url.appendingPathExtension("island-backup-test")
        #expect(try Data(contentsOf: backup) == original)
        let written = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        #expect(CursorHooksInstaller.isInstalled(written))
    }

    @Test func updateRefusesUnreadableSettingsAndLeavesThemAlone() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cursor-hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hooks.json")
        try Data("not json {".utf8).write(to: url)
        #expect(throws: CursorHooksInstaller.InstallerError.unreadableSettings) {
            try CursorHooksInstaller.update(fileAt: url, backupSuffix: "test") { $0 }
        }
        #expect(try String(contentsOf: url, encoding: .utf8) == "not json {")
    }

    @Test func installRefusesHookValuesItCannotReadAndChangesNothing() throws {
        let oddEvent: [String: Any] = ["version": 1, "hooks": ["stop": [["command": "echo hi # some-other-tool"], 42]]]
        #expect(throws: CursorHooksInstaller.InstallerError.unreadableSettings) {
            _ = try CursorHooksInstaller.installing(into: oddEvent, command: command)
        }
        #expect(throws: CursorHooksInstaller.InstallerError.unreadableSettings) {
            _ = try CursorHooksInstaller.installing(into: ["version": 1, "hooks": ["stop", "sessionEnd"]], command: command)
        }

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cursor-hooks-\(UUID())")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hooks.json")
        let original = try JSONSerialization.data(withJSONObject: oddEvent)
        try original.write(to: url)
        #expect(throws: CursorHooksInstaller.InstallerError.unreadableSettings) {
            try CursorHooksInstaller.update(fileAt: url, backupSuffix: "test") {
                try CursorHooksInstaller.installing(into: $0, command: command)
            }
        }
        #expect(try Data(contentsOf: url) == original)
    }

    @Test func updateCreatesAMissingFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("cursor-hooks-\(UUID())")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("sub/hooks.json")
        try CursorHooksInstaller.update(fileAt: url, backupSuffix: "test") {
            try CursorHooksInstaller.installing(into: $0, command: command)
        }
        #expect(FileManager.default.fileExists(atPath: url.path))
    }
}
