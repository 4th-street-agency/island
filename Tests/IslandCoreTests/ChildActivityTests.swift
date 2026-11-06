import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Round 7 (Isaac 2026-10-01): the island shows its primary activity plus at most one child, the next ongoing
/// activity, as a separate circle to its right, the way the iPhone's Dynamic Island splits.
@Suite struct ChildActivityTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func activity(_ id: String, _ kind: ActivityKind, _ presentation: LiveActivity.Presentation = .compact,
                  at offset: TimeInterval = 0, priority: Int? = nil, ongoing: Bool? = nil,
                  expires: TimeInterval? = nil) -> LiveActivity {
        LiveActivity(id: id, kind: kind, presentation: presentation, startedAt: t0 + offset,
                     expiresAt: expires.map { t0 + $0 }, priority: priority, ongoing: ongoing)
    }

    var breakNext: LiveActivity { activity("break.next", .screenBreak, priority: 35, ongoing: true) }

    // MARK: Which activities are ongoing

    @Test func ongoingKindsAreTheLongRunningOnes() {
        for kind in [ActivityKind.nowPlaying, .timer, .keepAwake, .download, .meeting] {
            #expect(activity("a", kind).isOngoing, "\(kind)")
        }
        for kind in [ActivityKind.hud, .trayDrop, .agentWaiting, .screenBreak, .notice, .charging, .accessory,
                     .screenshot, .agentDone] {
            #expect(!activity("a", kind).isOngoing, "\(kind)")
        }
    }

    @Test func theBreakLiveActivityIsOngoingButThePreBreakCountdownIsNot() {
        #expect(breakNext.isOngoing)
        #expect(breakNext.priority == 35)
        #expect(!activity("break.countdown", .screenBreak).isOngoing)
    }

    @Test func peeksAreNeverOngoing() {
        #expect(!activity("media.peek", .nowPlaying, .peek, priority: 70).isOngoing)
        #expect(!activity("timer.done", .timer, .peek, priority: 70).isOngoing)
        #expect(!activity("p", .nowPlaying, .peek, ongoing: true).isOngoing)
    }

    @Test func breakLiveActivitySitsBetweenKeepAwakeAndNowPlaying() {
        #expect(ActivityKind.keepAwake.defaultPriority < 35)
        #expect(35 < ActivityKind.nowPlaying.defaultPriority)
    }

    // MARK: Child selection

    @Test func childIsTheNextOngoingActivity() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0)?.id == "media")
        #expect(arbiter.child(now: t0)?.id == "break.next")
    }

    @Test func aSingleActivityHasNoChild() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0)?.id == "break.next")
        #expect(arbiter.child(now: t0) == nil)
    }

    @Test func atMostOneChildTheHighestPriorityOne() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("timer", .timer)))
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("keepAwake", .keepAwake)))
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0)?.id == "timer")
        #expect(arbiter.child(now: t0)?.id == "media")
    }

    @Test func transientActivitiesAreNeverChildren() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(breakNext))
        arbiter.apply(.upsert(activity("hud", .hud, .compactWide, expires: 2)))
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(activity("countdown", .screenBreak)))
        arbiter.apply(.upsert(activity("peek", .charging, .peek, expires: 3)))
        #expect(arbiter.primary(now: t0)?.id == "hud")
        // break.next is the only ongoing one, and it is hidden under the transient primary, not split out.
        #expect(arbiter.child(now: t0) == nil)
    }

    @Test func whileATransientShowsTheChildStays() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.child(now: t0)?.id == "break.next")
        arbiter.apply(.upsert(activity("peek", .charging, .peek, at: 1, expires: 4)))
        #expect(arbiter.primary(now: t0 + 2)?.id == "peek")
        // The child does not swap to Now Playing while the peek covers it.
        #expect(arbiter.child(now: t0 + 2)?.id == "break.next")
        #expect(arbiter.primary(now: t0 + 5)?.id == "media")
        #expect(arbiter.child(now: t0 + 5)?.id == "break.next")
    }

    @Test func childIsNeverTheSameKindAsTheMainOngoingActivity() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("demo.media", .nowPlaying, at: 1)))
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0 + 2)?.id == "demo.media")
        #expect(arbiter.child(now: t0 + 2)?.id == "break.next")
    }

    @Test func expiredActivitiesAreNotChildren() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("download", .download, expires: 1)))
        #expect(arbiter.child(now: t0)?.id == "media")
        #expect(arbiter.child(now: t0 + 2) == nil)
    }

    @Test func whenMusicStopsTheChildBecomesThePrimary() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(breakNext))
        arbiter.apply(.remove(id: "media"))
        #expect(arbiter.primary(now: t0)?.id == "break.next")
        #expect(arbiter.child(now: t0) == nil)
    }

    @Test func noChildWhileExpandedOrInTheDropZone() {
        let child = breakNext
        var machine = IslandStateMachine()
        #expect(machine.child(child) == child)
        machine.handle(.click, primary: nil)
        #expect(machine.child(child) == nil)
        machine.handle(.escape, primary: nil)
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.child(child) == nil)
        machine.handle(.dragEnded, primary: nil)
        #expect(machine.child(child) == child)
    }

    @Test func clickingTheChildOpensItsPage() {
        let media = activity("media", .nowPlaying)
        for (kind, tab) in [(ActivityKind.screenBreak, PanelTab.breaks), (.timer, .timer), (.nowPlaying, .media),
                            (.download, .tray), (.meeting, .calendar)] {
            var machine = IslandStateMachine()
            machine.handle(.selectTab(.clipboard), primary: nil)
            machine.handle(.clickChild(kind), primary: media)
            #expect(machine.isExpanded)
            #expect(machine.selectedTab == tab, "\(kind)")
        }
        // Keep awake has no page of its own: the last tab stays.
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.clickChild(.keepAwake), primary: media)
        #expect(machine.selectedTab == .clipboard)
    }

    /// VoiceOver (stress test 2026-10-30): the circle is read as its kind and its value.
    @Test func spokenLabelIsTheKindThenTheValue() {
        let timer = LiveActivity(id: "timer", kind: .timer, presentation: .compact, startedAt: t0, subtitle: "12:34")
        #expect(timer.spokenLabel() == "Timer, 12:34")
        #expect(activity("media", .nowPlaying).spokenLabel(title: "Blue in Green") == "Now Playing, Blue in Green")
        #expect(activity("media", .nowPlaying).spokenLabel(title: "") == "Now Playing")
        let next = LiveActivity(id: "break.next", kind: .screenBreak, presentation: .compact, startedAt: t0,
                                title: "Next break", subtitle: "12m")
        #expect(next.spokenLabel() == "Breaks, Next break, 12m")
    }

    // MARK: Child frame

    let floating = IslandMetrics(menuBarHeight: 30)
    let notched = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))

    @Test func floatingChildIsAnEightyFivePercentCircleCenteredOnTheIsland() throws {
        let island = floating.frameInCanvas(for: .compact)
        let child = try #require(floating.childFrameInCanvas(for: .compact))
        #expect(abs(child.width - 24.5 * 0.85) < 0.001)
        #expect(child.height == child.width)
        #expect(child.minX == island.maxX + 6)
        #expect(abs(child.midY - island.midY) < 0.001)
    }

    @Test func notchChildLeavesAGapBelowTheTopOfTheScreen() throws {
        let island = notched.frameInCanvas(for: .compact)
        let child = try #require(notched.childFrameInCanvas(for: .compact))
        #expect(abs(child.width - 32 * 0.85) < 0.001)
        #expect(child.height == child.width)
        #expect(child.minX == island.maxX + 6)
        #expect(abs(child.minY - 32 * 0.075) < 0.001)
        #expect(abs(child.midY - island.midY) < 0.001)
        // It never reaches into the notch band or the island's flared shoulder.
        let flareTip = island.maxX + notched.corners(for: .compact).topFlare
        #expect(child.minX >= flareTip)
    }

    /// The circle's contents are laid out at `childDiameter`, so it must be the 85% size the frame is: laid out at the
    /// full capsule height instead, the glyph stretched the circle back to about 32 pt on screen.
    @Test func childDiameterIsEightyFivePercentAndTheFrameUsesIt() throws {
        for metrics in [floating, notched, IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 33.5))] {
            #expect(abs(metrics.childDiameter - metrics.capsuleHeight * 0.85) < 0.001)
            #expect(metrics.childDiameter < metrics.capsuleHeight)
            for kind in [IslandShapeKind.compact, .compactWide, .peek] {
                let child = try #require(metrics.childFrameInCanvas(for: kind))
                #expect(child.width == metrics.childDiameter)
                #expect(child.height == metrics.childDiameter)
            }
        }
    }

    @Test func childFollowsTheIslandsWidthWithoutMovingTheIsland() throws {
        for metrics in [floating, notched] {
            for kind in [IslandShapeKind.compact, .compactWide, .peek] {
                let island = metrics.frameInCanvas(for: kind)
                let child = try #require(metrics.childFrameInCanvas(for: kind))
                #expect(child.minX == island.maxX + IslandMetrics.childGap)
                #expect(island.midX == IslandMetrics.canvas.width / 2)
            }
        }
    }

    /// Idle has a child place only in notch style, beside the bare notch (2026-10-30, the break as a side circle).
    @Test func noChildFrameForTheTallShapesOrFloatingIdle() {
        for kind in [IslandShapeKind.expanded, .dropZone, .captureCard] {
            #expect(floating.childFrameInCanvas(for: kind) == nil)
            #expect(notched.childFrameInCanvas(for: kind) == nil)
        }
        #expect(floating.childFrameInCanvas(for: .idle) == nil)
        #expect(notched.childFrameInCanvas(for: .idle) != nil)
    }

    @Test func canvasHoldsIslandGapChildAndShadowInEveryStyle() throws {
        let wideNotch = IslandMetrics(menuBarHeight: 44, notch: CGSize(width: 240, height: 40))
        for metrics in [floating, notched, wideNotch, IslandMetrics(menuBarHeight: 24)] {
            for kind in [IslandShapeKind.compact, .compactWide, .peek] {
                let child = try #require(metrics.childFrameInCanvas(for: kind))
                #expect(child.maxX + 40 <= IslandMetrics.canvas.width)
                #expect(child.maxY + 40 <= IslandMetrics.canvas.height)
            }
        }
    }

    // MARK: Hover (round 8): the island scales alone, and never into its child

    @Test func islandHoverIsTheFullScaleWithoutAChild() {
        for metrics in [floating, notched] {
            for kind in IslandShapeKind.allCases {
                #expect(metrics.hoverScale(for: kind, besideChild: false) == IslandMotion.hoverScale)
            }
        }
    }

    @Test func islandHoverStopsShortOfTheChild() throws {
        for metrics in [floating, notched] {
            for kind in [IslandShapeKind.compact, .compactWide, .peek] {
                let scale = metrics.hoverScale(for: kind, besideChild: true)
                let island = metrics.frameInCanvas(for: kind)
                let child = try #require(metrics.childFrameInCanvas(for: kind))
                // Scaled about its top center, the island's right edge moves out by half the growth.
                let grownMaxX = island.midX + island.width * scale / 2
                #expect(scale > 1)
                #expect(scale <= IslandMotion.hoverScale)
                #expect(child.minX - grownMaxX >= IslandMetrics.childHoverClearance - 0.0001, "\(kind)")
            }
        }
        // The narrow floating capsule keeps nearly all of it; the notch capsule, far wider, gets less.
        #expect(floating.hoverScale(for: .compact, besideChild: true) > 1.05)
        #expect(notched.hoverScale(for: .compact, besideChild: true) < 1.03)
    }

    @Test func childFrameIgnoresTheIslandsHover() {
        // The child's frame (and so its hit rect) depends on the shape alone, never on the island's scale.
        #expect(floating.childFrameInCanvas(for: .compact)?.minX == floating.frameInCanvas(for: .compact).maxX + 6)
    }

    // MARK: Split interpolation

    @Test func splitStartsAsTheIslandAndEndsAsTheCircle() throws {
        for metrics in [floating, notched] {
            for kind in [IslandShapeKind.compact, .compactWide, .peek] {
                #expect(metrics.childFrame(for: kind, split: 0) == metrics.frameInCanvas(for: kind))
                #expect(metrics.childFrame(for: kind, split: 1) == metrics.childFrameInCanvas(for: kind))
            }
        }
    }

    @Test func splitHalfwayIsBetweenTheTwo() {
        let start = floating.frameInCanvas(for: .compact)
        let end = floating.childFrameInCanvas(for: .compact)!
        let mid = floating.childFrame(for: .compact, split: 0.5)
        #expect(abs(mid.minX - (start.minX + end.minX) / 2) < 0.001)
        #expect(abs(mid.maxX - (start.maxX + end.maxX) / 2) < 0.001)
        #expect(abs(mid.minY - (start.minY + end.minY) / 2) < 0.001)
        #expect(abs(mid.height - (start.height + end.height) / 2) < 0.001)
        // Halfway the bubble still overlaps the island's right end, so the two read as one shape stretching.
        #expect(mid.minX < start.maxX)
        #expect(mid.maxX > start.maxX)
    }

    @Test func springOvershootMovesTheCircleButNeverSquashesIt() {
        let end = floating.childFrameInCanvas(for: .compact)!
        let over = floating.childFrame(for: .compact, split: 1.15)
        #expect(over.size == end.size)
        #expect(over.minY == end.minY)
        #expect(over.minX > end.minX)
        let under = floating.childFrame(for: .compact, split: -0.1)
        #expect(under.width <= floating.frameInCanvas(for: .compact).width)
        #expect(under.width >= end.width)
    }

    /// Isaac (round 8): softer than 220/18. The circle separates at about 0.25 s, overshoots a little and settles
    /// by about 0.55 s; the merge matches it, a touch firmer.
    @Test func splitSpringSeparatesAtAQuarterSecondAndSettlesByAboutHalfASecond() throws {
        #expect(IslandMotion.split == SpringSpec(stiffness: 140, damping: 16))
        #expect(IslandMotion.merge == SpringSpec(stiffness: 160, damping: 18))
        for metrics in [floating, notched] {
            let separation = metrics.childSeparation(for: .compact)
            let island = metrics.frameInCanvas(for: .compact)
            #expect(abs(metrics.childFrame(for: .compact, split: separation).minX - island.maxX) < 0.001)
            let times = Array(stride(from: 0.0, through: 1.5, by: 0.001))
            let separates = try #require(times.first { IslandMotion.split.value(at: $0) >= Double(separation) })
            #expect(separates > 0.2 && separates < 0.3, "separates at \(separates)")
            let peak = times.map { IslandMotion.split.value(at: $0) }.max() ?? 0
            #expect(peak > 1.02 && peak < 1.1, "overshoot \(peak)")
            let lastOff = times.last { abs(IslandMotion.split.value(at: $0) - 1) > 0.01 } ?? 0
            #expect(lastOff > 0.45 && lastOff < 0.65, "settles at \(lastOff)")
        }
    }

    @Test func springValueStartsAtZeroAndEndsAtOne() {
        let spring = SpringSpec(stiffness: 140, damping: 16)
        #expect(spring.value(at: 0) == 0)
        #expect(abs(spring.value(at: 3) - 1) < 0.0001)
        #expect(SpringSpec(stiffness: 100, damping: 40).value(at: 0.5) < 1)
    }

    @Test func splitAndMergeUseIslandSprings() {
        #expect(IslandMotion.childSpring(from: nil, to: "break.next") == IslandMotion.split)
        #expect(IslandMotion.childSpring(from: "break.next", to: "media") == IslandMotion.split)
        #expect(IslandMotion.childSpring(from: "break.next", to: nil) == IslandMotion.merge)
        for spring in [IslandMotion.split, IslandMotion.merge] {
            #expect(spring.dampingRatio < 1)
            #expect(spring.settleTime < 0.9)
        }
        // The split overshoots a little more than the merge, like the iPhone's.
        #expect(IslandMotion.split.dampingRatio < IslandMotion.merge.dampingRatio)
    }

    // MARK: The break countdown live activity

    @Test func liveCountdownShowsWholeMinutesRoundedUpThenSeconds() {
        #expect(BreakText.liveCountdown(720) == "12m")
        #expect(BreakText.liveCountdown(719.2) == "12m")
        #expect(BreakText.liveCountdown(661) == "12m")
        #expect(BreakText.liveCountdown(660) == "11m")
        #expect(BreakText.liveCountdown(61) == "2m")
        #expect(BreakText.liveCountdown(60) == "1m")
        #expect(BreakText.liveCountdown(59.2) == "1m")
        #expect(BreakText.liveCountdown(59) == "59s")
        #expect(BreakText.liveCountdown(45) == "45s")
        #expect(BreakText.liveCountdown(0.4) == "1s")
        #expect(BreakText.liveCountdown(0) == "0s")
        #expect(BreakText.liveCountdown(5400) == "90m")
    }

    /// Isaac 2026-10-01: as the child circle the break shows its time as text, digits large and the unit small.
    @Test func childValueSplitsDigitsFromTheUnit() {
        #expect(BreakText.childValue("12m") == BreakText.ChildValue(number: "12", unit: "m"))
        #expect(BreakText.childValue("45s") == BreakText.ChildValue(number: "45", unit: "s"))
        #expect(BreakText.childValue("90m") == BreakText.ChildValue(number: "90", unit: "m"))
        #expect(BreakText.childValue("7") == BreakText.ChildValue(number: "7", unit: ""))
        #expect(BreakText.childValue(BreakText.liveCountdown(719)) == BreakText.ChildValue(number: "12", unit: "m"))
    }

    /// Isaac 2026-11-03: paused, the circle drew "Paused · full screen" as a number and showed nothing. It shows the
    /// pause sign instead, idle or smart paused.
    @Test func aPausedBreakShowsThePauseSignNotANumber() {
        func live(_ subtitle: String, _ symbol: String) -> LiveActivity {
            LiveActivity(id: "breaks.live", kind: .screenBreak, presentation: .compact, startedAt: Date(),
                         subtitle: subtitle, symbol: symbol)
        }
        #expect(BreakText.childValue(of: live("12m", IslandSymbols.screenBreak))
            == BreakText.ChildValue(number: "12", unit: "m"))
        #expect(BreakText.childValue(of: live("Paused · full screen", IslandSymbols.breaksPaused)) == nil)
        #expect(BreakText.childValue(of: live("12m", IslandSymbols.breaksPaused)) == nil)
        #expect(BreakText.childValue(of: live("Paused · Zoom", IslandSymbols.screenBreak)) == nil)
        #expect(BreakText.childValue(of: LiveActivity(id: "t", kind: .hud, presentation: .compact, startedAt: Date(),
                                                      subtitle: "12m")) == nil)
    }

    @Test func liveCountdownTurnsAmberInTheLastMinute() {
        #expect(!BreakText.liveCountdownIsUrgent(60))
        #expect(!BreakText.liveCountdownIsUrgent(59.2))
        #expect(BreakText.liveCountdownIsUrgent(59))
        #expect(BreakText.liveCountdownIsUrgent(1))
    }

    @Test func liveCountdownShowsOnlyWhileFocusing() {
        var scheduler = BreakScheduler(now: t0)
        #expect(scheduler.showsLiveCountdown)
        scheduler.pause(until: t0 + 600, now: t0)
        _ = scheduler.tick(now: t0 + 1, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 10))
        #expect(!scheduler.showsLiveCountdown)
        scheduler.resume(now: t0 + 2)
        #expect(scheduler.showsLiveCountdown)
        _ = scheduler.startNow(now: t0 + 3)
        #expect(!scheduler.showsLiveCountdown)
    }

    @Test func liveCountdownProgressRunsTowardTheNextBreak() {
        var scheduler = BreakScheduler(now: t0)
        #expect(scheduler.progressToBreak == 0)
        scheduler.setFocus(300)
        #expect(abs(scheduler.progressToBreak - 0.25) < 0.0001)
        scheduler.setFocus(1200)
        #expect(scheduler.progressToBreak == 1)
    }
}
