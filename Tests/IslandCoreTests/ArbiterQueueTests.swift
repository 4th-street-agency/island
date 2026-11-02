import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Stress test fixes (2026-10-30): notices wait their turn instead of expiring unseen, the child circle is never lost
/// under a long non-ongoing primary, and in notch style the break live activity lives in the side circle.
@Suite struct ArbiterQueueTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func activity(_ id: String, _ kind: ActivityKind, _ presentation: LiveActivity.Presentation = .compact,
                  at offset: TimeInterval = 0, priority: Int? = nil, ongoing: Bool? = nil,
                  expires: TimeInterval? = nil, sideCircle: Bool = false) -> LiveActivity {
        LiveActivity(id: id, kind: kind, presentation: presentation, startedAt: t0 + offset,
                     expiresAt: expires.map { t0 + $0 }, priority: priority, ongoing: ongoing,
                     preferSideCircle: sideCircle)
    }

    /// "Time's up": a 5 s peek at priority 70, started at `offset`.
    func timesUp(at offset: TimeInterval = 0) -> LiveActivity {
        activity("timer.done", .timer, .peek, at: offset, priority: 70, expires: offset + 5)
    }

    var breakNext: LiveActivity { activity("break.next", .screenBreak, priority: 35, ongoing: true, sideCircle: true) }

    // MARK: 1. Notices over ongoing items

    @Test func aPeekShowsOverEveryOngoingCompact() {
        let ongoing = [activity("media", .nowPlaying), activity("timer", .timer), activity("download", .download),
                       activity("meeting", .meeting, .compactWide), activity("keepAwake", .keepAwake), breakNext]
        for item in ongoing {
            var arbiter = ActivityArbiter()
            arbiter.apply(.upsert(item))
            arbiter.apply(.upsert(timesUp()))
            #expect(arbiter.primary(now: t0)?.id == "timer.done", "\(item.id)")
        }
    }

    @Test func aPeekWaitsBehindTheHighOnes() {
        let high = [activity("hud", .hud, .compactWide, expires: 30), activity("agent", .agentWaiting),
                    activity("break.countdown", .screenBreak),
                    activity("capture.card", .screenshot, .card, priority: 96),
                    activity("capture.recording", .screenshot, priority: 97),
                    activity("capture.timer", .screenshot, priority: 96)]
        for item in high {
            var arbiter = ActivityArbiter()
            arbiter.apply(.upsert(item))
            arbiter.apply(.upsert(timesUp()))
            #expect(arbiter.primary(now: t0)?.id == item.id, "\(item.id)")
        }
    }

    @Test func theAgentAlertStillCoversItsOwnWaitingPill() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(activity("agentPeek", .agentWaiting, .peek, priority: 91, expires: 4)))
        #expect(arbiter.primary(now: t0)?.id == "agentPeek")
        #expect(arbiter.primary(now: t0 + 4)?.id == "agent")
    }

    @Test func aWaitingPeekGetsItsFullTimeOnceShown() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(timesUp()))
        #expect(arbiter.primary(now: t0)?.id == "agent")
        #expect(arbiter.primary(now: t0 + 20)?.id == "agent")
        arbiter.apply(.remove(id: "agent"))
        // Past its own expiry, but never shown: it shows now, for its whole 5 s.
        #expect(arbiter.primary(now: t0 + 30)?.id == "timer.done")
        #expect(arbiter.prune(now: t0 + 34) == false)
        #expect(arbiter.primary(now: t0 + 34)?.id == "timer.done")
        #expect(arbiter.primary(now: t0 + 35) == nil)
        #expect(arbiter.prune(now: t0 + 35) == true)
        #expect(arbiter.activities.isEmpty)
    }

    @Test func aPeekWaitsAtMostAMinute() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("countdown", .screenBreak)))
        arbiter.apply(.upsert(timesUp()))
        #expect(arbiter.primary(now: t0 + 59)?.id == "countdown")
        #expect(arbiter.prune(now: t0 + 59) == false)
        #expect(arbiter.prune(now: t0 + 60) == true)
        arbiter.apply(.remove(id: "countdown"))
        #expect(arbiter.primary(now: t0 + 61) == nil)
    }

    @Test func aShownPeekKeepsItsClockWhileCovered() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(timesUp()))
        #expect(arbiter.primary(now: t0)?.id == "timer.done")
        arbiter.apply(.upsert(activity("hud", .hud, .compactWide, at: 1, expires: 2.5)))
        #expect(arbiter.primary(now: t0 + 1)?.id == "hud")
        #expect(arbiter.primary(now: t0 + 3)?.id == "timer.done")
        #expect(arbiter.primary(now: t0 + 5) == nil)
    }

    @Test func peeksOfEqualRankQueueNewestFirst() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(activity("copied", .notice, .peek, at: 0, expires: 2)))
        arbiter.apply(.upsert(activity("charging", .charging, .peek, at: 1, expires: 4)))
        #expect(arbiter.primary(now: t0 + 2)?.id == "agent")
        arbiter.apply(.remove(id: "agent"))
        // The newest first, for its 3 s; then the older one, for its 2 s.
        #expect(arbiter.primary(now: t0 + 10)?.id == "charging")
        #expect(arbiter.primary(now: t0 + 12.9)?.id == "charging")
        #expect(arbiter.primary(now: t0 + 13)?.id == "copied")
        #expect(arbiter.primary(now: t0 + 14.9)?.id == "copied")
        #expect(arbiter.primary(now: t0 + 15) == nil)
    }

    @Test func aRepostedPeekStartsOver() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media.peek", .nowPlaying, .peek, priority: 70, expires: 2.5)))
        #expect(arbiter.primary(now: t0)?.id == "media.peek")
        arbiter.apply(.upsert(activity("agent", .agentWaiting, at: 1)))
        // A new track while covered: the new peek waits, then gets its full time.
        arbiter.apply(.upsert(activity("media.peek", .nowPlaying, .peek, at: 2, priority: 70, expires: 4.5)))
        #expect(arbiter.primary(now: t0 + 3)?.id == "agent")
        arbiter.apply(.remove(id: "agent"))
        #expect(arbiter.primary(now: t0 + 10)?.id == "media.peek")
        #expect(arbiter.primary(now: t0 + 12.4)?.id == "media.peek")
        #expect(arbiter.primary(now: t0 + 12.5) == nil)
    }

    @Test func ongoingAndHUDTimingIsUnchanged() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(activity("download", .download, expires: 1)))
        arbiter.apply(.upsert(activity("hud", .hud, .compactWide, expires: 1.5)))
        #expect(arbiter.primary(now: t0)?.id == "hud")
        #expect(arbiter.primary(now: t0 + 2)?.id == "agent")
        #expect(arbiter.prune(now: t0 + 2) == true)
        #expect(arbiter.activities.keys.sorted() == ["agent"])
    }

    // MARK: 2. The child under a long non-ongoing primary

    @Test func aMeetingIsTheChildBesideAWaitingAgent() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("agent", .agentWaiting)))
        arbiter.apply(.upsert(activity("meeting", .meeting, .compactWide)))
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        #expect(arbiter.primary(now: t0)?.id == "agent")
        #expect(arbiter.child(now: t0)?.id == "meeting")
    }

    @Test func aMeetingIsTheChildBesideARecording() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("capture.recording", .screenshot, priority: 97)))
        arbiter.apply(.upsert(activity("meeting", .meeting, .compactWide)))
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        #expect(arbiter.primary(now: t0)?.id == "capture.recording")
        #expect(arbiter.child(now: t0)?.id == "meeting")
    }

    @Test func aTimedPrimaryStillKeepsTheChildItHad() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("meeting", .meeting, .compactWide)))
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("hud", .hud, .compactWide, expires: 1.5)))
        #expect(arbiter.primary(now: t0)?.id == "hud")
        #expect(arbiter.child(now: t0)?.id == "media")
    }

    // MARK: 3. The break live activity as a side circle in notch style

    @Test func aSideCircleActivityNeverTakesThePillInNotchStyle() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0, notchStyle: true) == nil)
        #expect(arbiter.child(now: t0, notchStyle: true)?.id == "break.next")
        // Floating, it is the island as before.
        #expect(arbiter.primary(now: t0, notchStyle: false)?.id == "break.next")
        #expect(arbiter.child(now: t0, notchStyle: false) == nil)
    }

    @Test func besideAnotherActivityTheSideCircleIsTheChild() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("keepAwake", .keepAwake)))
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: t0, notchStyle: true)?.id == "keepAwake")
        #expect(arbiter.child(now: t0, notchStyle: true)?.id == "break.next")
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        #expect(arbiter.primary(now: t0, notchStyle: true)?.id == "media")
        #expect(arbiter.child(now: t0, notchStyle: true)?.id == "break.next")
    }

    @Test func aPeekOverTheSideCircleKeepsIt() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(breakNext))
        arbiter.apply(.upsert(timesUp()))
        #expect(arbiter.primary(now: t0, notchStyle: true)?.id == "timer.done")
        #expect(arbiter.child(now: t0, notchStyle: true)?.id == "break.next")
        #expect(arbiter.primary(now: t0 + 5, notchStyle: true) == nil)
        #expect(arbiter.child(now: t0 + 5, notchStyle: true)?.id == "break.next")
    }

    @Test func theNotchIdleShapeHasAChildPlace() throws {
        let notched = IslandMetrics(menuBarHeight: 38, notch: CGSize(width: 185, height: 32))
        let idle = notched.frameInCanvas(for: .idle)
        let child = try #require(notched.childFrameInCanvas(for: .idle))
        #expect(child.minX == idle.maxX + IslandMetrics.childGap)
        #expect(abs(child.midY - idle.midY) < 0.001)
        #expect(child.width == notched.childDiameter)
        // Floating, idle never has a child: anything ongoing would be the island itself.
        #expect(IslandMetrics(menuBarHeight: 30).childFrameInCanvas(for: .idle) == nil)
    }
}
