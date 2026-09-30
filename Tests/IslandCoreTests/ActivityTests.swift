import Foundation
import Testing
@testable import IslandCore

@Suite struct ActivityTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)

    func activity(_ id: String, _ kind: ActivityKind, at offset: TimeInterval = 0, expires: TimeInterval? = nil) -> LiveActivity {
        LiveActivity(id: id, kind: kind, presentation: .compact, startedAt: t0 + offset,
                     expiresAt: expires.map { t0 + $0 })
    }

    @Test func higherPriorityWins() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("meeting", .meeting)))
        #expect(arbiter.primary(now: t0)?.id == "meeting")
    }

    @Test func tiesGoToTheMostRecent() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("a", .download, at: 0)))
        arbiter.apply(.upsert(activity("b", .download, at: 5)))
        #expect(arbiter.primary(now: t0 + 6)?.id == "b")
    }

    @Test func expiredPeeksHandTheIslandBack() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.upsert(activity("hud", .hud, expires: 1.5)))
        #expect(arbiter.primary(now: t0 + 1)?.id == "hud")
        #expect(arbiter.primary(now: t0 + 2)?.id == "media")
        #expect(arbiter.prune(now: t0 + 2) == true)
        #expect(arbiter.activities.count == 1)
    }

    @Test func removeDropsAnActivity() {
        var arbiter = ActivityArbiter()
        arbiter.apply(.upsert(activity("media", .nowPlaying)))
        arbiter.apply(.remove(id: "media"))
        #expect(arbiter.primary(now: t0) == nil)
    }

    @Test func explicitPriorityOverridesTheKindDefault() {
        let peek = LiveActivity(id: "p", kind: .nowPlaying, presentation: .peek, startedAt: t0, priority: 70)
        #expect(peek.priority == 70)
        #expect(peek.shapeKind == .peek)
    }

    @Test func priorityOrderMatchesTheSpec() {
        let order: [ActivityKind] = [.hud, .trayDrop, .agentWaiting, .screenBreak, .meeting, .notice, .timer, .download, .nowPlaying, .keepAwake]
        let priorities = order.map(\.defaultPriority)
        #expect(priorities == priorities.sorted(by: >))
        #expect(ActivityKind.screenBreak.defaultPriority == 85)
    }

    @Test func swipesFollowTheFingersEitherWay() {
        #expect(SwipeClassifier.classify(dx: -50, dy: 3, directionInverted: true) == .left)
        #expect(SwipeClassifier.classify(dx: -50, dy: 3, directionInverted: false) == .right)
        #expect(SwipeClassifier.classify(dx: 2, dy: 40, directionInverted: true) == .down)
        #expect(SwipeClassifier.classify(dx: 2, dy: 40, directionInverted: false) == .up)
        #expect(SwipeClassifier.classify(dx: 10, dy: 12, directionInverted: true) == nil)
    }
}
