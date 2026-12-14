import Foundation
import Testing
@testable import IslandCore

/// The chips for the live activities, one menu bar item each since Isaac 2026-11-11 (no longer pills on the rail), and
/// what a native island leaves out.
@Suite struct EdgeChipsTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func activity(_ id: String, _ kind: ActivityKind, _ presentation: LiveActivity.Presentation = .compact,
                  at offset: TimeInterval = 0, priority: Int? = nil, ongoing: Bool? = nil,
                  expires: TimeInterval? = nil, title: String? = nil, subtitle: String? = nil) -> LiveActivity {
        LiveActivity(id: id, kind: kind, presentation: presentation, startedAt: t0 + offset,
                     expiresAt: expires.map { t0 + $0 }, title: title, subtitle: subtitle,
                     symbol: "star", tintHex: "#FFD60A", progress: 0.5, priority: priority, ongoing: ongoing)
    }

    var timer: LiveActivity { activity("timer", .timer, subtitle: "12m") }
    var breakLive: LiveActivity { activity("break.next", .screenBreak, priority: 35, ongoing: true, subtitle: "Next break in 12 minutes") }

    func chips(_ items: [LiveActivity], native: Bool = false, now: Date? = nil) -> (above: [EdgeChip], below: [EdgeChip]) {
        var arbiter = ActivityArbiter()
        items.forEach { arbiter.apply(.upsert($0)) }
        let now = now ?? t0
        return EdgeChips.make(primary: arbiter.primary(now: now), ranked: arbiter.ranked(now: now), nativeIsland: native)
    }

    @Test func aTimerAndABreakAreTwoChipsBelowHighestRankFirst() {
        let result = chips([breakLive, timer])
        #expect(result.above.isEmpty)
        #expect(result.below.map(\.id) == ["timer", "break.next"])
        #expect(result.below.first?.tool == .timer)
        #expect(result.below.last?.tool == .breaks)
    }

    @Test func aChargingPeekIsDroppedWithANativeIslandAndKeptWithout() {
        let peek = activity("charging", .charging, .peek, priority: 70, expires: 5, title: "Charging", subtitle: "80%")
        #expect(chips([peek], native: true).above.isEmpty)
        #expect(chips([peek]).above.map(\.id) == ["charging"])
    }

    @Test func theFocusNoticeIsDroppedWithANativeIsland() {
        let focus = activity("focus", .notice, .peek, expires: 5, title: "Do Not Disturb")
        #expect(chips([focus], native: true).above.isEmpty)
        #expect(chips([focus]).above.map(\.id) == ["focus"])
    }

    @Test func nowPlayingNeverAppearsBelowWithANativeIsland() {
        let media = activity("media", .nowPlaying, title: "Song")
        #expect(chips([media, timer], native: true).below.map(\.id) == ["timer"])
        #expect(chips([media, timer]).below.map(\.id) == ["timer", "media"])
    }

    @Test func hudAndAccessoryAreDroppedWithANativeIsland() {
        let hud = activity("hud", .hud, .compactWide, expires: 30)
        let accessory = activity("acc", .accessory, .card, priority: 70, expires: 5)
        #expect(chips([hud, accessory], native: true).above.isEmpty)
    }

    /// A level Island set from a trackpad slide is not shown by the native Dynamic Island (it shows only key presses),
    /// so on a rail only setup the menu bar item is the HUD's only place and it must stay (osd REPORT.md, section C).
    @Test func trackpadSlideHUDIsShown() {
        let slide = activity(EdgeChips.trackpadHUDID, .hud, .compactWide, expires: 30)
        #expect(chips([slide], native: true).above.map(\.id) == [EdgeChips.trackpadHUDID])
        #expect(menuBar([slide, timer], native: true).map(\.id) == ["timer", EdgeChips.trackpadHUDID])
        // The system's own changes (id "hud") are still left to the native island.
        let system = activity("hud", .hud, .compactWide, expires: 30)
        #expect(chips([system], native: true).above.isEmpty)
    }

    @Test func anAgentWaitingGoesAboveWithTheAgentsTool() {
        let agent = activity("agent", .agentWaiting, title: "Claude", subtitle: "Needs you")
        let result = chips([agent, timer])
        #expect(result.above.map(\.id) == ["agent"])
        #expect(result.above.first?.tool == .agents)
        #expect(result.below.map(\.id) == ["timer"])
    }

    @Test func anOngoingPrimaryShowsBelowNotAbove() {
        let result = chips([timer])
        #expect(result.above.isEmpty)
        #expect(result.below.map(\.id) == ["timer"])
    }

    @Test func twoActivitiesOfOneKindGiveOneChip() {
        let other = activity("timer2", .timer, at: 5, title: "Timer", subtitle: "3m")
        let result = chips([timer, other])
        #expect(result.below.count == 1)
        #expect(result.below.first?.id == "timer2")
    }

    @Test func valueKeepsAShortSubtitleAndDropsALongOne() {
        #expect(chips([timer]).below.first?.value == "12m")
        let long = chips([breakLive]).below.first
        #expect(long?.value == nil)
        #expect(long?.text == "\(ActivityKind.screenBreak.spokenName) · Next break in 12 minutes")
    }

    @Test func textJoinsTitleAndSubtitleAndFallsBackToTheKind() {
        #expect(chips([timer]).below.first?.text == "Timer · 12m")
        let titled = activity("t2", .timer, title: "Tea", subtitle: "4:59")
        #expect(chips([titled]).below.first?.text == "Tea · 4:59")
        let bare = activity("dl", .download)
        #expect(chips([bare]).below.first?.text == ActivityKind.download.spokenName)
    }

    @Test func aChipCarriesTheActivitysLook() {
        let chip = chips([timer]).below[0]
        #expect(chip.symbol == "star" && chip.tintHex == "#FFD60A" && chip.progress == 0.5 && chip.kind == .timer)
    }

    @Test func aKindWithNoToolHasNone() {
        let notice = activity("n", .notice, .peek, expires: 5, title: "Hi")
        #expect(chips([notice]).above.first?.tool == nil)
    }

    @Test func rankedOrdersByRankThenStartTime() {
        var arbiter = ActivityArbiter()
        let older = activity("a", .download, at: 0)
        let newer = activity("b", .download, at: 5)
        let high = activity("c", .timer, at: 1)
        [older, newer, high].forEach { arbiter.apply(.upsert($0)) }
        #expect(arbiter.ranked(now: t0 + 10).map(\.id) == ["c", "b", "a"])
    }

    @Test func rankedStartsNoNoticeClock() {
        var arbiter = ActivityArbiter()
        let notice = activity("n", .notice, .peek, expires: 5)
        arbiter.apply(.upsert(notice))
        #expect(arbiter.ranked(now: t0 + 40).map(\.id) == ["n"])
        // Asked through `ranked` at 40 s, then shown at 50 s: still its full 5 s from the first `primary`.
        #expect(arbiter.primary(now: t0 + 50)?.id == "n")
        #expect(arbiter.primary(now: t0 + 54)?.id == "n")
        #expect(arbiter.primary(now: t0 + 56) == nil)
    }

    @Test func emptyInputGivesNoChips() {
        let result = EdgeChips.make(primary: nil, ranked: [], nativeIsland: true)
        #expect(result.above.isEmpty && result.below.isEmpty)
    }

    @Test func anUntitledTimerLeadsWithItsKindAndSpokenLabelMatchesTheActivity() {
        let real = activity("timer", .timer, subtitle: "4:59")
        let chip = chips([real]).below[0]
        #expect(chip.text == "Timer · 4:59")
        #expect(chip.spokenLabel == real.spokenLabel())
        let keep = activity("keep", .keepAwake, subtitle: "On")
        #expect(chips([keep]).below.first?.text == "\(ActivityKind.keepAwake.spokenName) · On")
    }

    @Test func aChipWithNoSymbolTakesItsToolsSymbol() {
        var media = activity("media", .nowPlaying, title: "Song")
        media.symbol = nil
        let chip = chips([media]).below[0]
        #expect(chip.tool != nil)
        #expect(chip.symbol == chip.tool?.symbol)
        #expect(chips([timer]).below.first?.symbol == "star")
    }

    @Test func aDroppedPrimaryLetsTheBestWaitingActivityGoAbove() {
        let hud = activity("hud", .hud, .compactWide, expires: 30)
        let agent = activity("agent", .agentWaiting, title: "Claude", subtitle: "Needs you")
        var arbiter = ActivityArbiter()
        [hud, agent].forEach { arbiter.apply(.upsert($0)) }
        #expect(arbiter.primary(now: t0)?.id == "hud")
        let result = EdgeChips.make(primary: arbiter.primary(now: t0), ranked: arbiter.ranked(now: t0), nativeIsland: true)
        #expect(result.above.map(\.id) == ["agent"])
        // Without a native island the HUD stays the primary above.
        #expect(EdgeChips.make(primary: hud, ranked: [hud, agent], nativeIsland: false).above.map(\.id) == ["hud"])
        // A dropped notice never gives its place to another notice.
        let focus = activity("focus", .notice, .peek, expires: 5, title: "DND")
        let other = activity("n", .notice, .peek, expires: 5, title: "Hi")
        #expect(EdgeChips.make(primary: focus, ranked: [focus, other], nativeIsland: true).above.isEmpty)
    }

    // Menu bar live activities (Isaac 2026-11-11): one item each. Urgent rightmost (final review 2026-11-11, Isaac's
    // ruling): the ongoing ones lowest ranked first, then the waiting agents, then the primary notice.

    func menuBar(_ items: [LiveActivity], native: Bool = false, max: Int = 3) -> [EdgeChip] {
        var arbiter = ActivityArbiter()
        items.forEach { arbiter.apply(.upsert($0)) }
        return EdgeChips.menuBar(primary: arbiter.primary(now: t0), ranked: arbiter.ranked(now: t0), nativeIsland: native, max: max)
    }

    var agent: LiveActivity { activity("agent", .agentWaiting, title: "Claude", subtitle: "Needs you") }
    /// A peek that outranks an agent waiting, so it is the primary with one live.
    var peek: LiveActivity { activity("peek", .notice, .peek, priority: 95, expires: 5, title: "Copied") }

    @Test func menuBarReadsBreakThenTimerThenAgent() {
        #expect(menuBar([breakLive, timer, agent]).map(\.id) == ["break.next", "timer", "agent"])
        #expect(menuBar([breakLive, timer, agent]).map(\.kind) == [.screenBreak, .timer, .agentWaiting])
    }

    @Test func menuBarPutsTheOngoingOnesLowestRankedFirst() {
        let download = activity("dl", .download, subtitle: "40%")
        #expect(menuBar([timer, download]).map(\.id) == ["dl", "timer"])
        // The live break asks for 35, below the download's 50.
        #expect(menuBar([download, timer, breakLive]).map(\.id) == ["break.next", "dl", "timer"])
    }

    @Test func menuBarStopsAtMaxDroppingTheLowestRankedOngoingFirst() {
        #expect(menuBar([breakLive, timer, agent], max: 2).map(\.id) == ["timer", "agent"])
        #expect(menuBar([breakLive, timer], max: 1).map(\.id) == ["timer"])
        let download = activity("dl", .download)
        #expect(menuBar([download, breakLive, timer, agent]).map(\.id) == ["dl", "timer", "agent"])
    }

    @Test func aPeekPrimaryKeepsTheWaitingAgentAndTheTimer() {
        var arbiter = ActivityArbiter()
        [agent, timer, peek].forEach { arbiter.apply(.upsert($0)) }
        #expect(arbiter.primary(now: t0)?.id == "peek")
        let items = EdgeChips.menuBar(primary: arbiter.primary(now: t0), ranked: arbiter.ranked(now: t0), nativeIsland: false)
        #expect(items.map(\.id) == ["timer", "agent", "peek"])
    }

    @Test func theCapDropsOngoingThenExtraWaitingAgentsButNeverThePrimary() {
        let older = activity("agent.1", .agentWaiting, at: 0, title: "Claude", subtitle: "Needs you")
        let newer = activity("agent.2", .agentWaiting, at: 1, title: "Codex", subtitle: "Needs you")
        let ranked = [peek, newer, older, timer]
        // Waiting agents rank among themselves by start, the newer nearer the primary.
        #expect(EdgeChips.menuBar(primary: peek, ranked: ranked, nativeIsland: false).map(\.id) == ["agent.1", "agent.2", "peek"])
        #expect(EdgeChips.menuBar(primary: peek, ranked: ranked, nativeIsland: false, max: 4).map(\.id)
                == ["timer", "agent.1", "agent.2", "peek"])
        #expect(EdgeChips.menuBar(primary: peek, ranked: ranked, nativeIsland: false, max: 2).map(\.id) == ["agent.2", "peek"])
        #expect(EdgeChips.menuBar(primary: peek, ranked: ranked, nativeIsland: false, max: 1).map(\.id) == ["peek"])
    }

    @Test func aWaitingAgentPrimaryLeavesTheOtherWaitingAgentsLeftOfIt() {
        let other = activity("agent.2", .agentWaiting, at: -5, title: "Codex", subtitle: "Needs you")
        #expect(menuBar([other, agent, timer]).map(\.id) == ["timer", "agent.2", "agent"])
    }

    @Test func onlyWaitingAgentsJoinThePrimaryNotOtherNoticesOrOngoingOnes() {
        let agentPeek = activity("agentPeek.1", .agentWaiting, .peek, expires: 5, title: "Claude")
        let other = activity("n", .notice, .peek, expires: 5, title: "Hi")
        let ranked = [peek, agentPeek, other, timer]
        #expect(EdgeChips.menuBar(primary: peek, ranked: ranked, nativeIsland: false).map(\.id) == ["timer", "peek"])
    }

    @Test func menuBarDropsNowPlayingWithANativeIsland() {
        let media = activity("media", .nowPlaying, title: "Song")
        #expect(menuBar([media, timer], native: true).map(\.id) == ["timer"])
        #expect(menuBar([media], native: true).isEmpty)
        #expect(menuBar([media, timer]).map(\.id) == ["media", "timer"])
    }

    @Test func aDroppedPrimaryLetsTheWaitingAgentStandRightmost() {
        let hud = activity("hud", .hud, .compactWide, expires: 30)
        var arbiter = ActivityArbiter()
        [hud, agent, timer].forEach { arbiter.apply(.upsert($0)) }
        let items = EdgeChips.menuBar(primary: arbiter.primary(now: t0), ranked: arbiter.ranked(now: t0), nativeIsland: true)
        #expect(items.map(\.id) == ["timer", "agent"])
    }

    @Test func menuBarIsEmptyWithNoActivities() {
        #expect(EdgeChips.menuBar(primary: nil, ranked: [], nativeIsland: false).isEmpty)
        #expect(EdgeChips.menuBar(primary: nil, ranked: [], nativeIsland: true).isEmpty)
        #expect(EdgeChips.menuBar(primary: peek, ranked: [peek], nativeIsland: false, max: 0).isEmpty)
    }

    @Test func menuBarIdsAreTheActivitiesIds() {
        let agent = activity("agent.42", .agentWaiting, title: "Claude", subtitle: "Needs you")
        let items = menuBar([agent, timer, breakLive])
        #expect(Set(items.map(\.id)) == Set([agent.id, timer.id, breakLive.id]))
    }
}
