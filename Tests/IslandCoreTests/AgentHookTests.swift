import Foundation
import Testing
@testable import IslandCore

@Suite struct AgentHookTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    @Test func compactsANotificationHookInput() throws {
        let input = #"{"session_id":"abc","transcript_path":"/x.jsonl","cwd":"/Users/isaac/Projects/Island","hook_event_name":"Notification","message":"Claude needs your permission to use Bash"}"#
        let line = try #require(AgentHookCompactor.line(fromHookInput: Data(input.utf8),
                                                        environment: ["__CFBundleIdentifier": "com.apple.Terminal"], now: now))
        #expect(!line.contains("\n"))
        let decoded = try #require(AgentHookLine.decode(Data(line.utf8)))
        #expect(decoded.event == "Notification")
        #expect(decoded.session == "abc")
        #expect(decoded.message == "Claude needs your permission to use Bash")
        #expect(decoded.app == "com.apple.Terminal")
        #expect(decoded.time == now)
    }

    @Test func carriesTheNotificationType() throws {
        let input = #"{"session_id":"abc","cwd":"/tmp","hook_event_name":"Notification","notification_type":"idle_prompt","message":"Claude is waiting for your input"}"#
        let line = try #require(AgentHookCompactor.line(fromHookInput: Data(input.utf8), environment: [:], now: now))
        #expect(AgentHookLine.decode(Data(line.utf8))?.notificationType == "idle_prompt")
    }

    @Test func linesWrittenBeforeNotificationTypeExistedStillDecode() throws {
        let old = #"{"cwd":"/tmp","event":"Notification","message":"Claude needs your permission to use Bash","session":"abc","time":1790000000}"#
        let line = try #require(AgentHookLine.decode(Data(old.utf8)))
        #expect(line.notificationType == nil)
        #expect(line.message == "Claude needs your permission to use Bash")
    }

    @Test func termProgramMapsToABundleID() throws {
        let input = #"{"session_id":"abc","cwd":"/tmp","hook_event_name":"Stop"}"#
        let line = try #require(AgentHookCompactor.line(fromHookInput: Data(input.utf8),
                                                        environment: ["TERM_PROGRAM": "iTerm.app"], now: now))
        #expect(AgentHookLine.decode(Data(line.utf8))?.app == "com.googlecode.iterm2")
    }

    @Test func rejectsInputWithoutASession() {
        #expect(AgentHookCompactor.line(fromHookInput: Data(#"{"hook_event_name":"Stop"}"#.utf8), environment: [:], now: now) == nil)
        #expect(AgentHookCompactor.line(fromHookInput: Data("garbage".utf8), environment: [:], now: now) == nil)
    }

    @Test func inboxReaderReadsOnlyNewCompleteLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("inbox-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let a = AgentHookLine(event: "PreToolUse", session: "s", cwd: "/", message: nil, tool: "Bash", app: nil, time: now).encoded()!
        let b = AgentHookLine(event: "Stop", session: "s", cwd: "/", message: nil, tool: nil, app: nil, time: now).encoded()!
        try Data("\(a)\n\(b)\n{\"event\":\"Noti".utf8).write(to: url)
        let reader = AgentInboxReader(url: url)
        #expect(reader.readNew().map(\.event) == ["PreToolUse", "Stop"])

        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("fication\",\"session\":\"s\",\"cwd\":\"/\",\"time\":1790000000}\n".utf8))
        try handle.close()
        #expect(reader.readNew().map(\.event) == ["Notification"])
        #expect(reader.readNew().isEmpty)

        try Data("\(a)\n".utf8).write(to: url)   // truncated and rewritten
        #expect(reader.readNew().map(\.event) == ["PreToolUse"])
    }

    @Test func trimKeepsTheNewestWholeLines() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("trim-\(UUID()).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        let lines = (0..<1000).map { "line-\(String(format: "%04d", $0))-" + String(repeating: "x", count: 90) }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        AgentInboxReader.trim(url: url, maxBytes: 50_000, keepBytes: 10_000)
        let text = try String(contentsOf: url, encoding: .utf8)
        #expect(text.utf8.count <= 10_000)
        #expect(text.hasPrefix("line-"))
        #expect(text.hasSuffix(lines.last! + "\n"))
    }

    @Test func postToolUseKeepsItsTool() throws {
        let input = #"{"session_id":"abc","cwd":"/tmp","hook_event_name":"PostToolUse","tool_name":"Bash"}"#
        let line = try #require(AgentHookCompactor.line(fromHookInput: Data(input.utf8), environment: [:], now: now))
        let decoded = try #require(AgentHookLine.decode(Data(line.utf8)))
        #expect(decoded.event == "PostToolUse")
        #expect(decoded.tool == "Bash")
    }

    @Test func inboxTimesKeepFractionsOfASecond() throws {
        let time = Date(timeIntervalSince1970: 1_790_000_000.123456)
        let line = AgentHookLine(event: "Stop", session: "abc", cwd: "/tmp", message: nil, tool: nil, app: nil, time: time)
        let encoded = try #require(line.encoded())
        #expect(AgentHookLine.decode(Data(encoded.utf8))?.time == time)
    }
}
