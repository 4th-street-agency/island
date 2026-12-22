import Foundation
import Testing
@testable import IslandCore

@Suite struct PermissionHookWaitTests {
    let start = Date(timeIntervalSince1970: 1_790_000_000)
    let toolUse = #"{"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_1","name":"Bash","input":{"command":"touch a.txt"}}]}}"#
    let toolResult = #"{"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_1","content":"The user doesn't want to proceed with this tool use.","is_error":true}]}}"#

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("transcript-\(UUID()).jsonl")
    }

    private func append(_ text: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
    }

    private func input(suggestions: [[String: Any]] = []) -> PermissionHookInput {
        PermissionHookInput(session: "abc", cwd: "/tmp", transcriptPath: nil, tool: "Bash",
                            input: ["command": "touch a.txt"], suggestions: suggestions)
    }

    private func outcome(_ event: PermissionHookWait.Event, _ input: PermissionHookInput? = nil) -> PermissionHookWait.Outcome? {
        PermissionHookWait(start: start, input: input ?? self.input()).handle(event)
    }

    // MARK: Transcript

    @Test func onlyLinesAppendedAfterStartCount() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data((toolResult + "\n").utf8).write(to: url)
        let tail = TranscriptTail(path: url.path)
        #expect(!tail.sawToolResult())
        try append(toolUse + "\n", to: url)
        #expect(!tail.sawToolResult())
        try append(toolResult + "\n", to: url)
        #expect(tail.sawToolResult())
        #expect(!tail.sawToolResult())
    }

    @Test func aResultCountsWhenOtherLinesFollowInTheSameRead() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data().write(to: url)
        let tail = TranscriptTail(path: url.path)
        try append("\(toolUse)\n\(toolResult)\n\(toolUse)\n{\"type\":", to: url)
        #expect(tail.sawToolResult())
        #expect(!tail.sawToolResult())
    }

    @Test func aPartialLineWaitsForItsNewline() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data().write(to: url)
        let tail = TranscriptTail(path: url.path)
        try append(toolResult, to: url)
        #expect(!tail.sawToolResult())
        try append("\n", to: url)
        #expect(tail.sawToolResult())
    }

    @Test func anUnreadableTranscriptNeverAnswers() throws {
        #expect(!TranscriptTail(path: nil).sawToolResult())
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let tail = TranscriptTail(path: url.path)
        try Data((toolResult + "\n").utf8).write(to: url)
        #expect(!tail.sawToolResult())
        try append(toolResult + "\n", to: url)
        #expect(!tail.sawToolResult())
    }

    @Test func aShrunkTranscriptRestartsAtItsNewEnd() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("\(toolResult)\n\(toolUse)\n\(toolResult)\n".utf8).write(to: url)
        let tail = TranscriptTail(path: url.path)
        try append(String(toolResult.prefix(20)), to: url)
        #expect(!tail.sawToolResult())
        try Data((toolResult + "\n").utf8).write(to: url)
        #expect(!tail.sawToolResult())
        try append(toolResult + "\n", to: url)
        #expect(tail.sawToolResult())
    }

    @Test func isToolResultReadsTheMessageContent() {
        #expect(TranscriptTail.isToolResult(Data(toolResult.utf8)))
        #expect(!TranscriptTail.isToolResult(Data(toolUse.utf8)))
        #expect(!TranscriptTail.isToolResult(Data(#"{"type":"user","message":{"role":"user","content":"hello"}}"#.utf8)))
        #expect(!TranscriptTail.isToolResult(Data("garbage tool_result".utf8)))
    }

    // MARK: Wait

    @Test func allowPrintsTheDecision() throws {
        let result = try #require(outcome(.reply("allow\n")))
        #expect(result.end == .island)
        #expect(result.reply == .allow)
        #expect(result.output != nil)
        #expect(result.output == PermissionDecision.output(for: .allow, input: input()))
    }

    @Test func anAnswerInTheTerminalWinsOverAReplySeenInTheSamePoll() {
        let wait = PermissionHookWait(start: start, input: input())
        #expect(wait.handle([.reply("allow"), .transcriptAnswered, .tick(start)]) == .init(output: nil, end: .terminal, reply: nil))
        #expect(wait.handle([.reply("allow"), .parentGone]) == .init(output: nil, end: .gone, reply: nil))
        #expect(wait.handle([.closed, .transcriptAnswered])?.end == .terminal)
        #expect(wait.handle([.tick(start.addingTimeInterval(600)), .reply("deny")])?.reply == .deny)
        #expect(wait.handle([.tick(start)]) == nil)
        #expect(wait.handle([]) == nil)
    }

    @Test func denyAndAllowSessionPrint() throws {
        let denied = try #require(outcome(.reply("deny")))
        #expect(denied.output != nil)
        #expect(denied == .init(output: PermissionDecision.output(for: .deny, input: input()), end: .island, reply: .deny))

        let asked = input(suggestions: [["type": "addDirectories", "directories": ["/tmp"], "destination": "localSettings"]])
        let session = try #require(outcome(.reply("allowSession"), asked))
        #expect(session.output != nil)
        #expect(session == .init(output: PermissionDecision.output(for: .allowSession, input: asked), end: .island,
                                 reply: .allowSession))
    }

    @Test func allowSessionWithoutUsableSuggestionsIsSilent() {
        #expect(outcome(.reply("allowSession")) == .init(output: nil, end: .gone, reply: nil))
    }

    @Test func aClosedConnectionIsSilent() {
        #expect(outcome(.closed) == .init(output: nil, end: .gone, reply: nil))
    }

    @Test func anUnknownLineIsSilent() {
        for line in ["", "yes", "ALLOW", "allow deny", "allow\nallow"] {
            #expect(outcome(.reply(line)) == .init(output: nil, end: .gone, reply: nil))
        }
    }

    @Test func parentGoneIsSilent() {
        #expect(outcome(.parentGone) == .init(output: nil, end: .gone, reply: nil))
    }

    @Test func dismissAndTheTranscriptCountAsTerminal() {
        #expect(outcome(.reply("dismiss\n")) == .init(output: nil, end: .terminal, reply: nil))
        #expect(outcome(.transcriptAnswered) == .init(output: nil, end: .terminal, reply: nil))
    }

    @Test func givesUpSilentlyAt590Seconds() {
        #expect(outcome(.tick(start.addingTimeInterval(589.9))) == nil)
        #expect(outcome(.tick(start.addingTimeInterval(590))) == .init(output: nil, end: .timeout, reply: nil))
    }
}
