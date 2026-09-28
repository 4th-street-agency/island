import Foundation
import Testing
@testable import IslandCore

@Suite struct AgentSessionStoreTests {
    func hook(_ event: String, _ session: String = "s1", at t: TimeInterval, message: String? = nil) -> AgentHookLine {
        AgentHookLine(event: event, session: session, cwd: "/Users/isaac/Projects/Island", message: message,
                      tool: nil, app: "com.apple.Terminal", time: Date(timeIntervalSince1970: t))
    }

    func file(_ status: String?, at t: TimeInterval, name: String? = "Notch") -> ClaudeSessionFile {
        ClaudeSessionFile(pid: 42, sessionID: "s1", name: name, cwd: "/Users/isaac", entrypoint: "claude-desktop",
                          status: status, updatedAt: Date(timeIntervalSince1970: t))
    }

    @Test func notificationMeansWaiting() {
        var store = AgentSessionStore()
        store.apply(hook("Notification", at: 100, message: "Claude needs your permission to use Bash"))
        let session = store.sessions["s1"]
        #expect(session?.state == .waiting("Claude needs your permission to use Bash"))
        #expect(session?.title == "Island")
        #expect(session?.ownerBundleID == "com.apple.Terminal")
        #expect(store.waiting.count == 1)
    }

    @Test func promptSubmitClearsWaitingAndStopFinishes() {
        var store = AgentSessionStore()
        store.apply(hook("Notification", at: 100))
        store.apply(hook("UserPromptSubmit", at: 110))
        #expect(store.sessions["s1"]?.state == .working)
        #expect(store.anyWorking)
        store.apply(hook("Stop", at: 120))
        #expect(store.sessions["s1"]?.state == .finished)
    }

    @Test func olderHookLinesDoNotOverrideNewerState() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", at: 200))
        store.apply(hook("Notification", at: 100))
        #expect(store.sessions["s1"]?.state == .working)
    }

    @Test func sessionEndRemovesTheSession() {
        var store = AgentSessionStore()
        store.apply(hook("PreToolUse", at: 100))
        store.apply(hook("SessionEnd", at: 110))
        #expect(store.sessions.isEmpty)
    }

    @Test func sessionFilesNameAndStateSessions() {
        var store = AgentSessionStore()
        store.sync(claudeFiles: [file("busy", at: 100)])
        let session = store.sessions["s1"]
        #expect(session?.title == "Notch")
        #expect(session?.state == .working)
        #expect(session?.ownerPID == 42)
        #expect(session?.fromFile == true)
    }

    @Test func newerHookWaitingBeatsAnOlderFileStatus() {
        var store = AgentSessionStore()
        store.sync(claudeFiles: [file("busy", at: 100)])
        store.apply(hook("Notification", at: 110))
        store.sync(claudeFiles: [file("busy", at: 100)])
        #expect(store.sessions["s1"]?.state.isWaiting == true)
        store.sync(claudeFiles: [file("busy", at: 120)])
        #expect(store.sessions["s1"]?.state == .working)
    }

    @Test func sessionsVanishWhenTheirFileDoes() {
        var store = AgentSessionStore()
        store.sync(claudeFiles: [file("idle", at: 100)])
        store.sync(claudeFiles: [])
        #expect(store.sessions.isEmpty)
    }

    @Test func codexSessionsSyncAndDrop() {
        var store = AgentSessionStore()
        let summary = CodexSessionSummary(sessionID: "c1", cwd: "/Users/isaac/Projects/Island", state: .working,
                                          updatedAt: Date(timeIntervalSince1970: 100), limits: nil)
        store.sync(codex: [summary])
        #expect(store.sessions["c1"]?.source == .codex)
        #expect(store.sessions["c1"]?.title == "Island")
        store.sync(codex: [])
        #expect(store.sessions["c1"] == nil)
    }

    @Test func pruneDropsStaleHookOnlySessions() {
        var store = AgentSessionStore()
        store.apply(hook("PreToolUse", at: 0))
        store.prune(now: Date(timeIntervalSince1970: 2 * 3600 + 1))
        #expect(store.sessions.isEmpty)
    }

    @Test func claudeStatusMapping() {
        #expect(AgentSession.State(claudeStatus: "busy") == .working)
        #expect(AgentSession.State(claudeStatus: "idle") == .idle)
        #expect(AgentSession.State(claudeStatus: "needs_input")?.isWaiting == true)
        #expect(AgentSession.State(claudeStatus: "awaiting_approval")?.isWaiting == true)
        #expect(AgentSession.State(claudeStatus: nil) == nil)
        #expect(AgentSession.State(claudeStatus: "weird") == nil)
    }

    @Test func titles() {
        #expect(AgentTitle.project(fromCWD: "/Users/isaac/Projects/Island") == "Island")
        #expect(AgentTitle.project(fromCWD: "/Users/isaac") == "Home")
        #expect(AgentTitle.project(fromCWD: "/Users/isaac/Library/Application Support/Claude/scratch-workspaces/a/b") == "Claude Code")
        #expect(AgentTitle.project(fromCWD: "", fallback: "Codex") == "Codex")
    }

    func cursorHook(_ event: String, _ session: String = "cur1", at t: TimeInterval, message: String? = nil,
                    cwd: String = "/Users/isaac/Projects/Island") -> AgentHookLine {
        AgentHookLine(event: event, session: session, cwd: cwd, message: message, tool: nil,
                      app: "com.todesktop.230313mzl4w4u92", time: Date(timeIntervalSince1970: t))
    }

    @Test func cursorSessionStartIsIdle() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.sessionStart", at: 100))
        let session = store.sessions["cur1"]
        #expect(session?.source == .cursor)
        #expect(session?.state == .idle)
        #expect(session?.title == "Island")
        #expect(session?.ownerBundleID == "com.todesktop.230313mzl4w4u92")
    }

    @Test func cursorPromptAndRanAreWorkingAndClearPending() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.pending", at: 100))
        #expect(store.sessions["cur1"]?.pendingSince == Date(timeIntervalSince1970: 100))
        store.apply(cursorHook("cursor.ran", at: 101))
        #expect(store.sessions["cur1"]?.state == .working)
        #expect(store.sessions["cur1"]?.pendingSince == nil)

        store.apply(cursorHook("cursor.pending", at: 102))
        store.apply(cursorHook("cursor.prompt", at: 103))
        #expect(store.sessions["cur1"]?.state == .working)
        #expect(store.sessions["cur1"]?.pendingSince == nil)
    }

    @Test func cursorPendingIsPromotedToWaitingAfterFourSecondsButNotBeforeThree() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.pending", at: 100))
        store.promotePendingCursor(now: Date(timeIntervalSince1970: 103))
        #expect(store.sessions["cur1"]?.state != .waiting("Cursor may need you"))
        store.promotePendingCursor(now: Date(timeIntervalSince1970: 104))
        #expect(store.sessions["cur1"]?.state == .waiting("Cursor may need you"))
    }

    @Test func cursorRanClearsAPromotedWait() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.pending", at: 100))
        store.promotePendingCursor(now: Date(timeIntervalSince1970: 105))
        #expect(store.sessions["cur1"]?.state.isWaiting == true)
        store.apply(cursorHook("cursor.ran", at: 106))
        #expect(store.sessions["cur1"]?.state == .working)
    }

    @Test func cursorStopStatusesMapToFinishedIdleOrFinishedWithAMessage() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.stop", at: 100, message: "completed"))
        #expect(store.sessions["cur1"]?.state == .finished)
        #expect(store.sessions["cur1"]?.message == nil)

        store.apply(cursorHook("cursor.stop", "cur2", at: 100, message: "aborted"))
        #expect(store.sessions["cur2"]?.state == .idle)

        store.apply(cursorHook("cursor.stop", "cur3", at: 100, message: "error"))
        #expect(store.sessions["cur3"]?.state == .finished)
        #expect(store.sessions["cur3"]?.message == "Stopped with an error")
    }

    @Test func cursorSessionEndRemovesTheSession() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.sessionStart", at: 100))
        store.apply(cursorHook("cursor.sessionEnd", at: 110))
        #expect(store.sessions["cur1"] == nil)
    }

    @Test func cursorTitleFallsBackToCursorWhenCWDIsEmpty() {
        var store = AgentSessionStore()
        store.apply(cursorHook("cursor.sessionStart", at: 100, cwd: ""))
        #expect(store.sessions["cur1"]?.title == "Cursor")
    }

    @Test func promotePendingCursorIgnoresNonCursorSessions() {
        var store = AgentSessionStore()
        store.apply(hook("PreToolUse", at: 100))
        store.promotePendingCursor(now: Date(timeIntervalSince1970: 200))
        #expect(store.sessions["s1"]?.state == .working)
    }

    @Test func parsesARealSessionFile() throws {
        let json = #"{"pid":14126,"sessionId":"f0250ed2","cwd":"/Users/isaacwinters","startedAt":1790607400346,"version":"2.1.281","kind":"interactive","entrypoint":"claude-desktop","name":"Notch","status":"busy","updatedAt":1790615878168,"statusUpdatedAt":1790615878168}"#
        let file = try #require(ClaudeSessionFileParser.parse(Data(json.utf8)))
        #expect(file.pid == 14126)
        #expect(file.sessionID == "f0250ed2")
        #expect(file.name == "Notch")
        #expect(file.status == "busy")
        #expect(file.updatedAt == Date(timeIntervalSince1970: 1_790_615_878.168))
    }
}
