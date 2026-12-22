import Foundation
import Testing
@testable import IslandCore

@Suite struct AgentSessionStoreTests {
    func hook(_ event: String, _ session: String = "s1", at t: TimeInterval, message: String? = nil,
              type: String? = nil) -> AgentHookLine {
        AgentHookLine(event: event, session: session, cwd: "/Users/isaac/Projects/Island", message: message,
                      tool: nil, app: "com.apple.Terminal", time: Date(timeIntervalSince1970: t), notificationType: type)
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

    @Test func worktreeSessionsTitleAsRepoAndName() {
        #expect(AgentTitle.project(fromCWD: "/Users/isaac/Projects/Island/.claude/worktrees/agent-ad74b87b5cdc11c57")
            == "Island, agent-ad74b87b5cdc11c57")
        #expect(AgentTitle.project(fromCWD: "/Users/isaac/Projects/Island/.claude/worktrees/fix-hud/Sources")
            == "Island, fix-hud")
        #expect(AgentTitle.project(fromCWD: "/Users/isaac/Projects/Island/.claude") == ".claude")
    }

    func session(_ id: String, title: String = "Island", branch: String? = nil) -> AgentSession {
        AgentSession(id: id, source: .claude, title: title, state: .idle, updatedAt: .distantPast, branch: branch)
    }

    @Test func readsTheBranchFromHeadFileText() {
        #expect(AgentTitle.branch(fromHead: "ref: refs/heads/fix/stress-system\n") == "fix/stress-system")
        #expect(AgentTitle.branch(fromHead: "d16a930aa7e1f6cf3e1c0a0c1fd2a5b8b0b1d111\n") == nil)
        #expect(AgentTitle.branch(fromHead: "") == nil)
    }

    @Test func uniqueTitlesAreLeftAlone() {
        let tagged = AgentTitle.distinguished([session("aaaa1111", title: "Island"), session("bbbb2222", title: "Notch")])
        #expect(tagged.map(\.title) == ["Island", "Notch"])
    }

    @Test func sharedTitlesGetTheBranchWhenKnown() {
        let tagged = AgentTitle.distinguished([session("aaaa1111", branch: "main"), session("bbbb2222", branch: "fix/hud")])
        #expect(tagged.map(\.title) == ["Island (main)", "Island (fix/hud)"])
    }

    @Test func sharedTitlesFallBackToTheLastFourOfTheID() {
        let tagged = AgentTitle.distinguished([session("aaaa1111"), session("bbbb2222", branch: "main")])
        #expect(tagged.map(\.title) == ["Island (1111)", "Island (main)"])
    }

    @Test func sameBranchAndTitleStillGetsTheIDTag() {
        let tagged = AgentTitle.distinguished([session("aaaa1111", branch: "main"), session("bbbb2222", branch: "main")])
        #expect(tagged.map(\.title) == ["Island (main 1111)", "Island (main 2222)"])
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

    // MARK: Notification types (I3)

    @Test func idlePromptNotificationMeansIdleNotWaiting() {
        var store = AgentSessionStore()
        store.apply(hook("Stop", at: 100))
        store.apply(hook("Notification", at: 160, message: "Claude is waiting for your input", type: "idle_prompt"))
        #expect(store.sessions["s1"]?.state == .idle)
        #expect(store.waiting.isEmpty)
    }

    @Test func authSuccessNotificationIsIgnored() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", at: 100))
        store.apply(hook("Notification", at: 110, message: "Signed in", type: "auth_success"))
        #expect(store.sessions["s1"]?.state == .working)
        #expect(store.sessions["s1"]?.updatedAt == Date(timeIntervalSince1970: 100))
    }

    @Test func permissionAndElicitationNotificationsMeanWaiting() {
        var store = AgentSessionStore()
        store.apply(hook("Notification", "a", at: 100, message: "Claude needs your permission to use Bash", type: "permission_prompt"))
        store.apply(hook("Notification", "b", at: 100, message: "Claude has a question", type: "elicitation_dialog"))
        #expect(store.sessions["a"]?.state == .waiting("Claude needs your permission to use Bash"))
        #expect(store.sessions["b"]?.state == .waiting("Claude has a question"))
    }

    @Test func untypedIdleMessageFallsBackToIdle() {
        var store = AgentSessionStore()
        store.apply(hook("Stop", at: 100))
        store.apply(hook("Notification", at: 160, message: "Claude is waiting for your input"))
        #expect(store.sessions["s1"]?.state == .idle)
        store.apply(hook("Notification", at: 170, message: "Claude needs your permission to use Bash"))
        #expect(store.sessions["s1"]?.state == .waiting("Claude needs your permission to use Bash"))
    }

    // MARK: Replayed inbox at launch (I4)

    @Test func staleRestoredAlertsFromHookOnlySessionsDowngradeToIdle() {
        let now = Date(timeIntervalSince1970: 10_000)
        var store = AgentSessionStore()
        store.apply(hook("Notification", "old", at: 10_000 - 15 * 60, message: "Claude needs your permission to use Bash"))
        store.apply(hook("Notification", "fresh", at: 10_000 - 60, message: "Claude needs your permission to use Bash"))
        store.apply(cursorHook("cursor.pending", "oldCursor", at: 10_000 - 15 * 60))
        store.apply(cursorHook("cursor.pending", "freshCursor", at: 10_000 - 60))
        store.sync(claudeFiles: [ClaudeSessionFile(pid: 7, sessionID: "live", name: "Live", cwd: "/tmp", entrypoint: nil,
                                                   status: "waiting for approval", updatedAt: Date(timeIntervalSince1970: 10_000 - 15 * 60))])
        store.downgradeStaleAlerts(now: now)
        #expect(store.sessions["old"]?.state == .idle)
        #expect(store.sessions["fresh"]?.state == .waiting("Claude needs your permission to use Bash"))
        #expect(store.sessions["oldCursor"]?.state == .idle)
        #expect(store.sessions["oldCursor"]?.pendingSince == nil)
        #expect(store.sessions["freshCursor"]?.pendingSince == Date(timeIntervalSince1970: 10_000 - 60))
        #expect(store.sessions["live"]?.state == .waiting("Needs your input"))
        store.promotePendingCursor(now: now)
        #expect(store.sessions["oldCursor"]?.state == .idle)
        #expect(store.sessions["freshCursor"]?.state == .waiting("Cursor may need you"))
    }

    // MARK: Turning a source off (M5)

    @Test func removingASourceDropsHookOnlySessionsToo() {
        var store = AgentSessionStore()
        store.apply(hook("Notification", "hookOnly", at: 100, message: "Claude needs your permission to use Bash"))
        store.sync(claudeFiles: [file("busy", at: 100)])
        store.apply(cursorHook("cursor.prompt", at: 100))
        store.removeSessions(from: .claude)
        #expect(store.sessions["hookOnly"] == nil)
        #expect(store.sessions["s1"] == nil)
        #expect(store.sessions["cur1"]?.source == .cursor)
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

    @Test func postToolUseLeavesSessionsAlone() {
        var store = AgentSessionStore()
        store.apply(hook("Notification", at: 100, message: "Claude needs your permission to use Bash"))
        let before = store.sessions["s1"]
        store.apply(hook("PostToolUse", at: 110))
        #expect(store.sessions["s1"]?.state == .waiting("Claude needs your permission to use Bash"))
        #expect(store.sessions["s1"]?.updatedAt == before?.updatedAt)
        store.apply(hook("PostToolUse", "unknown", at: 120))
        #expect(store.sessions["unknown"] == nil)
    }
}
