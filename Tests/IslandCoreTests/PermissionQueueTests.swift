import Foundation
import Testing
@testable import IslandCore

/// The waiting prompts, their card and their keys (Isaac 2026-12-21: "approved, go with socket option").
@Suite struct PermissionQueueTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)

    func prompt(_ id: String, _ session: String = "s1", tool: String = "Bash", at offset: TimeInterval = 0,
                canAllowSession: Bool = true) -> PendingPermission {
        PendingPermission(id: id, session: session, cwd: "/Users/x/Projects/Island", tool: tool,
                          summary: "touch a.txt", app: nil, time: t0 + offset, canAllowSession: canAllowSession)
    }

    func queue(_ items: PendingPermission...) -> PermissionQueue {
        var queue = PermissionQueue()
        for item in items { _ = queue.add(item) }
        return queue
    }

    func line(_ event: String, _ session: String = "s1", tool: String? = nil, at offset: TimeInterval) -> AgentHookLine {
        AgentHookLine(event: event, session: session, cwd: "/tmp", message: nil, tool: tool, app: nil, time: t0 + offset)
    }

    @Test func oldestFirstEvenWhenTheyArriveOutOfOrder() {
        let queue = queue(prompt("t2", at: 2), prompt("t1", at: 1))
        #expect(queue.items.map(\.id) == ["t1", "t2"])
        #expect(queue.front?.id == "t1")
        #expect(queue.counter == "1 of 2")
    }

    @Test func counterShowsOnlyWithMoreThanOne() {
        #expect(queue(prompt("a")).counter == nil)
        #expect(queue().counter == nil)
    }

    @Test func addingTheSameIDTwiceKeepsOne() {
        var queue = queue(prompt("a"))
        let result1 = queue.add(prompt("a", at: 1))
        #expect(!result1)
        #expect(queue.items == [prompt("a")])
    }

    @Test func answeringTwiceAnswersOnce() {
        var queue = queue(prompt("a"))
        let result2 = queue.answer("a")
        #expect(result2?.id == "a")
        let result3 = queue.answer("a")
        #expect(result3 == nil)
        let result4 = queue.remove(id: "a")
        #expect(result4 == nil)
    }

    @Test func removingAnUnknownIDChangesNothing() {
        var queue = queue(prompt("a"))
        let before = queue
        let result5 = queue.remove(id: "b")
        #expect(result5 == nil)
        #expect(queue == before)
    }

    @Test func theTitleShowsHiddenCharacters() {
        var pending = prompt("a")
        pending.cwd = "/tmp/ab\u{202E}cd"
        #expect(PermissionCard.title(for: pending, sessions: []) == "ab�cd")
    }

    @Test func anOfferTheHookDidNotDescribeIsNotShown() {
        let request = PermissionWireRequest(id: "a", session: "s1", cwd: "/tmp", tool: "Bash", summary: "ls", app: nil,
                                            time: t0, canAllowSession: true)
        #expect(!PendingPermission(request: request).canAllowSession)
    }

    @Test func pendingCarriesCanAllowSession() {
        for allowed in [false, true] {
            let request = PermissionWireRequest(id: "a", session: "s1", cwd: "/tmp", tool: "Bash", summary: "ls",
                                                app: "com.apple.Terminal", time: t0, canAllowSession: allowed,
                                                sessionGrant: allowed ? "Bash: ls:*" : nil)
            #expect(PendingPermission(request: request)
                    == PendingPermission(id: "a", session: "s1", cwd: "/tmp", tool: "Bash", summary: "ls",
                                         app: "com.apple.Terminal", time: t0, canAllowSession: allowed,
                                         sessionGrant: allowed ? "Bash: ls:*" : nil))
        }
    }

    @Test func sameSecondLinesCompareByTheirFraction() {
        var queue = queue(prompt("a", at: 0.4))
        let result6 = queue.apply(line("Stop", at: 0.2))
        #expect(result6.isEmpty)
        let result7 = queue.apply(line("Stop", at: 0.4))
        #expect(result7.isEmpty)
        let result8 = queue.apply(line("Stop", at: 0.6))
        #expect(result8.map(\.id) == ["a"])
        #expect(queue.items.isEmpty)
    }

    @Test func twoSessionsAskingAtOnce() {
        var queue = queue(prompt("a", "s1"), prompt("b", "s2", at: 1))
        let result9 = queue.removeSession("s1")
        #expect(result9.map(\.id) == ["a"])
        #expect(queue.items.map(\.id) == ["b"])
    }

    @Test func oneSessionAskingTwiceInARow() {
        var queue = queue(prompt("first", at: 1), prompt("second", at: 3))
        let result10 = queue.apply(line("PostToolUse", tool: "Bash", at: 2))
        #expect(result10.map(\.id) == ["first"])
        #expect(queue.items.map(\.id) == ["second"])
    }

    @Test func postToolUseClearsOnlyThatSessionsOlderPromptForTheSameTool() {
        var queue = queue(prompt("edit", tool: "Edit"), prompt("bash", at: 1), prompt("other", "s2", at: 1))
        let result11 = queue.apply(line("PostToolUse", tool: "Bash", at: 2))
        #expect(result11.map(\.id) == ["bash"])
        #expect(queue.items.map(\.id) == ["edit", "other"])
    }

    @Test(arguments: ["UserPromptSubmit", "Stop", "SessionEnd"])
    func promptSubmitStopAndSessionEndClearEveryOlderPromptOfTheSession(event: String) {
        var queue = queue(prompt("a", tool: "Edit"), prompt("b", at: 1), prompt("newer", at: 3))
        let result12 = queue.apply(line(event, at: 2))
        #expect(result12.map(\.id) == ["a", "b"])
        #expect(queue.items.map(\.id) == ["newer"])
    }

    @Test func anOlderLineNeverClearsANewerPrompt() {
        var queue = queue(prompt("a", at: 2))
        let result13 = queue.apply(line("Stop", at: 1))
        #expect(result13.isEmpty)
        #expect(queue.items.map(\.id) == ["a"])
    }

    @Test func otherSessionsAndOtherEventsAreUntouched() {
        var queue = queue(prompt("a"))
        let result14 = queue.apply(line("Notification", at: 1))
        #expect(result14.isEmpty)
        let result15 = queue.apply(line("PreToolUse", tool: "Bash", at: 1))
        #expect(result15.isEmpty)
        let result16 = queue.apply(line("Stop", "s2", at: 1))
        #expect(result16.isEmpty)
        #expect(queue.items.map(\.id) == ["a"])
    }

    @Test func cardActivityFollowsTheFront() {
        #expect(PermissionCard.activity(for: queue()) == nil)
        let card = PermissionCard.activity(for: queue(prompt("a", tool: "mcp__a__b")))
        #expect(card?.id == "agentPermission")
        #expect(card?.kind == .agentWaiting)
        #expect(card?.presentation == .card)
        #expect(card?.priority == 92)
        #expect(card?.startedAt == t0)
        #expect(card?.title == "MCP")
        #expect(card?.subtitle == "touch a.txt")
        #expect(card?.symbol == "hand.raised.fill")
        #expect(card?.tintHex == "#FF5FA2")
    }

    /// The session's own waiting pill and "needs you" peek, both later than the card.
    func ownAlerts(_ session: String) -> [LiveActivity] {
        [LiveActivity(id: "agent.\(session)", kind: .agentWaiting, presentation: .compact, startedAt: t0 + 1,
                      symbol: "hand.raised.fill"),
         LiveActivity(id: "agentPeek.\(session)", kind: .agentWaiting, presentation: .peek, startedAt: t0 + 1,
                      expiresAt: t0 + 5, symbol: "hand.raised.fill", priority: 91)]
    }

    @Test func cardWinsOverTheSessionsOwnAlertsButNotTheHUD() throws {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(try #require(PermissionCard.activity(for: queue(prompt("a"))))))
        for activity in ownAlerts("s1") { arbiter.apply(.upsert(activity)) }
        #expect(arbiter.primary(now: t0 + 1)?.id == PermissionCard.activityID)
        arbiter.apply(.upsert(LiveActivity(id: "hud", kind: .hud, presentation: .compactWide, startedAt: t0 + 1,
                                           expiresAt: t0 + 3)))
        #expect(arbiter.primary(now: t0 + 1)?.id == "hud")
    }

    @Test func cardTitleUsesTheSessionTitle() {
        let session = AgentSession(id: "s1", source: .claude, title: "Island (main)", state: .working, updatedAt: t0)
        #expect(PermissionCard.title(for: prompt("a"), sessions: [session]) == "Island (main)")
        #expect(PermissionCard.title(for: prompt("a"), sessions: []) == "Island")
    }

    func key(_ characters: String?, modified: Bool = false, keyboard: Bool = true, inFront: Bool = true,
             canAllowSession: Bool = true, armed: Bool = true) -> PermissionReply? {
        PermissionKeys.reply(for: characters, commandOptionOrControl: modified, islandHasKeyboard: keyboard,
                             cardInFront: inFront, armed: armed, canAllowSession: canAllowSession)
    }

    @Test func keysMapYSN() {
        #expect(key("y") == .allow)
        #expect(key("Y") == .allow)
        #expect(key("s") == .allowSession)
        #expect(key("n") == .deny)
        #expect(key("x") == nil)
        #expect(key(nil) == nil)
    }

    @Test func sNeedsAnAllowableSession() {
        #expect(key("s", canAllowSession: false) == nil)
        #expect(key("y", canAllowSession: false) == .allow)
        #expect(key("n", canAllowSession: false) == .deny)
    }

    @Test func modifiedKeysNeverAnswer() {
        for characters in ["y", "s", "n"] { #expect(key(characters, modified: true) == nil) }
    }

    @Test func keysNeedTheIslandToHaveTheKeyboard() {
        for characters in ["y", "s", "n"] {
            #expect(key(characters, keyboard: false) == nil)
            #expect(key(characters, inFront: false) == nil)
            #expect(key(characters, armed: false) == nil)
        }
    }

    func menuBar(_ items: [LiveActivity], covered: Set<String>) -> [EdgeChip] {
        var arbiter = ActivityArbiter()
        items.forEach { arbiter.apply(.upsert($0)) }
        return EdgeChips.menuBar(primary: arbiter.primary(now: t0 + 1), ranked: arbiter.ranked(now: t0 + 1),
                                 nativeIsland: false, covered: covered)
    }

    @Test func thePromptStandsForItsSessionInTheMenuBar() throws {
        let queue = queue(prompt("a"))
        #expect(queue.coveredActivityIDs == ["agent.s1", "agentPeek.s1"])
        let card = try #require(PermissionCard.activity(for: queue))
        let others = ownAlerts("s1") + [ownAlerts("s2")[0]]
        let ids = menuBar([card] + others, covered: queue.coveredActivityIDs).map(\.id)
        #expect(Set(ids) == ["agentPermission", "agent.s2"])
        #expect(menuBar(others, covered: self.queue().coveredActivityIDs).map(\.id).contains("agent.s1"))
        // A covered primary counts as none.
        #expect(menuBar([ownAlerts("s1")[1]], covered: queue.coveredActivityIDs).isEmpty)
    }

    @Test func thePromptsMenuBarItemOpensTheAgentsCard() throws {
        let card = try #require(PermissionCard.activity(for: queue(prompt("a"))))
        #expect(menuBar([card], covered: []).first?.tool?.tab == .agents)
    }

    @Test func aPromptMustSettleBeforeItCanBeAnswered() {
        #expect(!PermissionCard.mayAnswer(frontSince: t0, now: t0))
        #expect(!PermissionCard.mayAnswer(frontSince: t0, now: t0 + 0.49))
        #expect(PermissionCard.mayAnswer(frontSince: t0, now: t0 + 0.5))
    }

    @Test func onlyTheSettledFrontPromptTakesAnAnswer() {
        let queue = queue(prompt("a"), prompt("b", at: 1))
        func accepts(_ reply: PermissionReply, _ id: String, after: TimeInterval = 1) -> Bool {
            PermissionCard.accepts(reply, for: id, in: queue, frontSince: t0, now: t0 + after)
        }
        for reply in [PermissionReply.allow, .allowSession, .deny] {
            #expect(accepts(reply, "a"))
            #expect(!accepts(reply, "a", after: 0.49))
            #expect(!accepts(reply, "b"))
            #expect(!accepts(reply, "gone"))
            #expect(!PermissionCard.accepts(reply, for: "a", in: PermissionQueue(), frontSince: t0, now: t0 + 1))
        }
        #expect(!accepts(.dismiss, "a"))
    }

    @Test func allowForThisSessionNeedsTheOffer() {
        let queue = queue(prompt("a", canAllowSession: false))
        #expect(!PermissionCard.accepts(.allowSession, for: "a", in: queue, frontSince: t0, now: t0 + 1))
        #expect(PermissionCard.accepts(.allow, for: "a", in: queue, frontSince: t0, now: t0 + 1))
    }
}
