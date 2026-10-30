import Foundation
import Testing
@testable import IslandCore

@Suite struct AgentDoneNoticeTests {
    func hook(_ event: String, _ session: String = "s1", at t: TimeInterval, cwd: String = "/Users/isaac/Projects/Island") -> AgentHookLine {
        AgentHookLine(event: event, session: session, cwd: cwd, message: nil, tool: nil, app: nil,
                      time: Date(timeIntervalSince1970: t))
    }

    func at(_ t: TimeInterval) -> Date { Date(timeIntervalSince1970: t) }

    // MARK: When a finish deserves a notice

    @Test func aLongTurnGetsANotice() {
        #expect(AgentDoneNotice.shouldNotify(enabled: true, workStartedAt: at(100), finishedAt: at(160)))
        #expect(AgentDoneNotice.shouldNotify(enabled: true, workStartedAt: at(100), finishedAt: at(1000)))
    }

    @Test func aShortTurnGetsNone() {
        #expect(!AgentDoneNotice.shouldNotify(enabled: true, workStartedAt: at(100), finishedAt: at(159)))
    }

    @Test func theSettingTurnsNoticesOff() {
        #expect(!AgentDoneNotice.shouldNotify(enabled: false, workStartedAt: at(100), finishedAt: at(1000)))
    }

    @Test func aTurnWithNoKnownStartGetsNone() {
        #expect(!AgentDoneNotice.shouldNotify(enabled: true, workStartedAt: nil, finishedAt: at(1000)))
    }

    // MARK: The store remembers when work began

    @Test func workStartIsWhenTheTurnBegan() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", at: 100))
        store.apply(hook("PreToolUse", at: 130))
        store.apply(hook("PreToolUse", at: 150))
        store.apply(hook("Stop", at: 170))
        #expect(store.sessions["s1"]?.workStartedAt == at(100))
        #expect(store.sessions["s1"]?.updatedAt == at(170))
    }

    @Test func aWaitInTheMiddleDoesNotRestartTheClock() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", at: 100))
        store.apply(hook("Notification", at: 120))
        store.apply(hook("PreToolUse", at: 140))
        #expect(store.sessions["s1"]?.workStartedAt == at(100))
    }

    @Test func aNewTurnRestartsTheClock() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", at: 100))
        store.apply(hook("Stop", at: 110))
        store.apply(hook("UserPromptSubmit", at: 500))
        #expect(store.sessions["s1"]?.workStartedAt == at(500))
    }

    @Test func liveSessionFilesAlsoStartTheClock() {
        var store = AgentSessionStore()
        let busy = ClaudeSessionFile(pid: 1, sessionID: "f1", name: nil, cwd: "/Users/isaac/Projects/Island",
                                     entrypoint: nil, status: "busy", updatedAt: at(100))
        store.sync(claudeFiles: [busy])
        #expect(store.sessions["f1"]?.workStartedAt == at(100))
        var idle = busy
        idle.status = "idle"
        idle.updatedAt = at(200)
        store.sync(claudeFiles: [idle])
        #expect(store.sessions["f1"]?.workStartedAt == at(100))
    }

    @Test func codexRescansKeepTheClock() {
        var store = AgentSessionStore()
        func summary(_ state: AgentSession.State, _ t: TimeInterval) -> CodexSessionSummary {
            CodexSessionSummary(sessionID: "c1", cwd: "/Users/isaac/Projects/Island", state: state, updatedAt: at(t), limits: nil)
        }
        store.sync(codex: [summary(.working, 100)])
        store.sync(codex: [summary(.working, 130)])
        #expect(store.sessions["c1"]?.workStartedAt == at(100))
    }

    // MARK: List order

    @Test func rowsKeepFirstSeenOrderWithWaitingOnTop() {
        var store = AgentSessionStore()
        store.apply(hook("UserPromptSubmit", "a", at: 100))
        store.apply(hook("UserPromptSubmit", "b", at: 110))
        store.apply(hook("UserPromptSubmit", "c", at: 120))
        // Fresh activity on "a" must not move it.
        store.apply(hook("PreToolUse", "a", at: 300))
        #expect(store.sorted.map(\.id) == ["a", "b", "c"])
        store.apply(hook("Notification", "c", at: 310))
        #expect(store.sorted.map(\.id) == ["c", "a", "b"])
        store.apply(hook("Notification", "b", at: 320))
        #expect(store.sorted.map(\.id) == ["b", "c", "a"])
    }
}
