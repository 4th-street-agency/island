import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad event hold") struct TrackpadEventHoldTests {
    private let t0: TimeInterval = 10

    private func candidate() -> TrackpadEventHold {
        var h = TrackpadEventHold()
        #expect(h.setPhase(.candidate, at: t0) == nil)
        return h
    }

    @Test func idlePassesEverything() {
        var h = TrackpadEventHold()
        let kinds: [TrackpadPointerEvent] = [.moved, .leftDown, .pressure, .dragged, .leftUp, .moved]
        for (i, kind) in kinds.enumerated() {
            let (verdict, release) = h.event(kind, at: t0 + Double(i) * 0.01)
            #expect(verdict == .pass)
            #expect(release == nil)
        }
        #expect(h.deadline == nil)
        #expect(h.expire(now: t0 + 5) == nil)
        #expect(h.flush() == nil)
    }

    @Test func armingDropsTheHeldClickAndSwallowsItsUp() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.05) == .drop(through: 1))
        #expect(h.deadline == nil)
        #expect(h.event(.moved, at: t0 + 0.06) == (.swallow, nil))
        #expect(h.event(.dragged, at: t0 + 0.07) == (.swallow, nil))
        #expect(h.event(.pressure, at: t0 + 0.08) == (.swallow, nil))
        #expect(h.event(.leftUp, at: t0 + 0.09) == (.swallow, nil))
    }

    @Test func upAfterTheLiftOfASwallowedDownIsSwallowed() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.05) == .drop(through: 1))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.event(.leftUp, at: t0 + 0.21) == (.swallow, nil))
        #expect(h.event(.leftDown, at: t0 + 0.5) == (.pass, nil))
        #expect(h.event(.leftUp, at: t0 + 0.6) == (.pass, nil))
    }

    @Test func aQuickClickNearTheEdgeReplaysAtOnce() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.leftUp, at: t0 + 0.08) == (.hold(2), .replay(through: 2)))
        #expect(h.deadline == nil)
        #expect(h.expire(now: t0 + 1) == nil)
    }

    @Test func clickAndDragNearTheEdgeIsReplayedInOrder() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.dragged, at: t0 + 0.05) == (.hold(2), nil))
        #expect(h.event(.dragged, at: t0 + 0.1) == (.hold(3), nil))
        #expect(h.expire(now: t0 + 0.25) == .replay(through: 3))
        #expect(h.deadline == nil)
        h.replayed(through: 3)
        #expect(h.event(.dragged, at: t0 + 0.3) == (.pass, nil))
        #expect(h.event(.pressure, at: t0 + 0.31) == (.pass, nil))
        #expect(h.event(.leftUp, at: t0 + 0.4) == (.pass, nil))
    }

    @Test func aDownReplayedByTheDeadlineKeepsItsUp() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.expire(now: t0 + 0.25) == .replay(through: 1))
        h.replayed(through: 1)
        #expect(h.setPhase(.armed, at: t0 + 0.4) == nil)
        #expect(h.event(.moved, at: t0 + 0.45) == (.swallow, nil))
        #expect(h.event(.leftUp, at: t0 + 0.5) == (.pass, nil))
    }

    @Test func noReplayBeforeTheDeadline() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.expire(now: t0 + 0.24) == nil)
        #expect(h.deadline == t0 + 0.25)
    }

    @Test func pointerMotionReplays() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.idle, at: t0 + 0.05) == .replay(through: 1))
        #expect(h.deadline == nil)
    }

    @Test func buttonEventsWaitBehindAPendingReplay() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.leftUp, at: t0 + 0.05) == (.hold(2), .replay(through: 2)))
        #expect(h.setPhase(.idle, at: t0 + 0.06) == nil)
        #expect(h.event(.leftDown, at: t0 + 0.07) == (.hold(3), .replay(through: 3)))
        h.replayed(through: 2)
        #expect(h.event(.leftUp, at: t0 + 0.08) == (.hold(4), .replay(through: 4)))
        h.replayed(through: 4)
        #expect(h.event(.leftDown, at: t0 + 0.2) == (.pass, nil))
    }

    @Test func movedAndPressureDoNotWaitBehindAReplay() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.leftUp, at: t0 + 0.05) == (.hold(2), .replay(through: 2)))
        #expect(h.event(.moved, at: t0 + 0.06) == (.pass, nil))
        #expect(h.event(.pressure, at: t0 + 0.07) == (.pass, nil))
    }

    @Test func flushReplaysEverythingHeld() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.dragged, at: t0 + 0.01) == (.hold(2), nil))
        #expect(h.event(.pressure, at: t0 + 0.02) == (.hold(3), nil))
        #expect(h.flush() == .replay(through: 3))
        #expect(h.deadline == nil)
        #expect(h.flush() == nil)
        h.replayed(through: 3)
        #expect(h.event(.leftUp, at: t0 + 0.03) == (.pass, nil))
    }

    @Test func movedPassesWhileACandidateHoldsAClick() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.moved, at: t0 + 0.01) == (.pass, nil))
        #expect(h.deadline == t0 + 0.25)
    }

    @Test func theRestOfAnExpiredPressPassesUntilItLeavesCandidate() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.expire(now: t0 + 0.3) == .replay(through: 1))
        h.replayed(through: 1)
        #expect(h.event(.leftUp, at: t0 + 0.35) == (.pass, nil))
        #expect(h.event(.leftDown, at: t0 + 0.4) == (.pass, nil))
        #expect(h.event(.leftUp, at: t0 + 0.45) == (.pass, nil))
        #expect(h.setPhase(.idle, at: t0 + 0.5) == nil)
        #expect(h.setPhase(.candidate, at: t0 + 0.6) == nil)
        #expect(h.event(.leftDown, at: t0 + 0.7) == (.hold(2), nil))
    }

    @Test func armingAtOrPastTheDeadlineReplaysInsteadOfDropping() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.26) == .replay(through: 1))
        h.replayed(through: 1)
        #expect(h.event(.leftUp, at: t0 + 0.3) == (.pass, nil))
    }

    @Test func anEventPastAMissedDeadlineReplaysInOrder() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.dragged, at: t0 + 0.3) == (.hold(2), .replay(through: 2)))
        h.replayed(through: 2)
        #expect(h.event(.leftUp, at: t0 + 0.35) == (.pass, nil))
    }

    @Test func armedSwallowsANewClickAndItsUp() {
        var h = TrackpadEventHold()
        #expect(h.setPhase(.armed, at: t0) == nil)
        #expect(h.event(.leftDown, at: t0 + 0.1) == (.swallow, nil))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.event(.dragged, at: t0 + 0.21) == (.swallow, nil))
        #expect(h.event(.leftUp, at: t0 + 0.22) == (.swallow, nil))
        #expect(h.event(.dragged, at: t0 + 0.23) == (.pass, nil))
    }

    @Test func sequenceNumbersOnlyGrow() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.05) == .drop(through: 1))
        #expect(h.event(.leftUp, at: t0 + 0.1) == (.swallow, nil))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.setPhase(.candidate, at: t0 + 0.3) == nil)
        #expect(h.event(.leftDown, at: t0 + 0.4) == (.hold(2), nil))
        #expect(h.deadline == t0 + 0.4 + TrackpadEventHold.maxHold)
    }

    // MARK: - Right button

    @Test func rightEventsPassWhenIdle() {
        var h = TrackpadEventHold()
        let kinds: [TrackpadPointerEvent] = [.rightDown, .pressure, .rightDragged, .rightUp, .moved]
        for (i, kind) in kinds.enumerated() {
            let (verdict, release) = h.event(kind, at: t0 + Double(i) * 0.01)
            #expect(verdict == .pass)
            #expect(release == nil)
        }
        #expect(h.deadline == nil)
        #expect(h.flush() == nil)
    }

    @Test func rightClickInACandidateReplaysAtItsUp() {
        var h = candidate()
        #expect(h.event(.rightDown, at: t0) == (.hold(1), nil))
        #expect(h.deadline == t0 + TrackpadEventHold.maxHold)
        #expect(h.event(.rightUp, at: t0 + 0.08) == (.hold(2), .replay(through: 2)))
        #expect(h.deadline == nil)
        #expect(h.expire(now: t0 + 1) == nil)
    }

    @Test func armingDropsAHeldRightClickAndSwallowsItsUp() {
        var h = candidate()
        #expect(h.event(.rightDown, at: t0) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.05) == .drop(through: 1))
        #expect(h.deadline == nil)
        #expect(h.event(.rightDragged, at: t0 + 0.06) == (.swallow, nil))
        #expect(h.event(.pressure, at: t0 + 0.07) == (.swallow, nil))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.event(.rightUp, at: t0 + 0.21) == (.swallow, nil))
        #expect(h.event(.rightDown, at: t0 + 0.5) == (.pass, nil))
        #expect(h.event(.rightUp, at: t0 + 0.6) == (.pass, nil))
    }

    @Test func aRightDownReplayedByTheDeadlineKeepsItsUp() {
        var h = candidate()
        #expect(h.event(.rightDown, at: t0) == (.hold(1), nil))
        #expect(h.expire(now: t0 + 0.25) == .replay(through: 1))
        h.replayed(through: 1)
        #expect(h.setPhase(.armed, at: t0 + 0.4) == nil)
        #expect(h.event(.moved, at: t0 + 0.45) == (.swallow, nil))
        #expect(h.event(.rightUp, at: t0 + 0.5) == (.pass, nil))
    }

    @Test func rightDraggedFollowsItsDown() {
        var h = candidate()
        #expect(h.event(.rightDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.rightDragged, at: t0 + 0.05) == (.hold(2), nil))
        #expect(h.event(.pressure, at: t0 + 0.06) == (.hold(3), nil))
        #expect(h.event(.rightDragged, at: t0 + 0.1) == (.hold(4), nil))
        #expect(h.expire(now: t0 + 0.25) == .replay(through: 4))
        h.replayed(through: 4)
        #expect(h.event(.rightDragged, at: t0 + 0.3) == (.pass, nil))
        #expect(h.event(.pressure, at: t0 + 0.31) == (.pass, nil))
        #expect(h.event(.rightUp, at: t0 + 0.4) == (.pass, nil))
    }

    @Test func leftAndRightKeepSeparateFates() {
        var h = TrackpadEventHold()
        #expect(h.event(.leftDown, at: t0) == (.pass, nil))
        #expect(h.setPhase(.candidate, at: t0 + 0.05) == nil)
        #expect(h.event(.rightDown, at: t0 + 0.1) == (.hold(1), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.15) == .drop(through: 1))
        #expect(h.event(.leftUp, at: t0 + 0.2) == (.pass, nil))
        #expect(h.event(.rightUp, at: t0 + 0.25) == (.swallow, nil))
    }

    @Test func aLeftUpReplaysAHeldRightDownWithIt() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.rightDown, at: t0 + 0.01) == (.hold(2), nil))
        #expect(h.event(.leftUp, at: t0 + 0.05) == (.hold(3), .replay(through: 3)))
        #expect(h.deadline == nil)
        h.replayed(through: 3)
        #expect(h.event(.rightDragged, at: t0 + 0.06) == (.pass, nil))
        #expect(h.event(.rightUp, at: t0 + 0.07) == (.pass, nil))
    }

    @Test func armingSwallowsBothHeldButtons() {
        var h = candidate()
        #expect(h.event(.leftDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.rightDown, at: t0 + 0.01) == (.hold(2), nil))
        #expect(h.setPhase(.armed, at: t0 + 0.05) == .drop(through: 2))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.event(.rightUp, at: t0 + 0.21) == (.swallow, nil))
        #expect(h.event(.leftUp, at: t0 + 0.22) == (.swallow, nil))
    }

    @Test func armedSwallowsANewRightClickAndItsUp() {
        var h = TrackpadEventHold()
        #expect(h.setPhase(.armed, at: t0) == nil)
        #expect(h.event(.rightDown, at: t0 + 0.1) == (.swallow, nil))
        #expect(h.setPhase(.idle, at: t0 + 0.2) == nil)
        #expect(h.event(.rightDragged, at: t0 + 0.21) == (.swallow, nil))
        #expect(h.event(.rightUp, at: t0 + 0.22) == (.swallow, nil))
        #expect(h.event(.rightDragged, at: t0 + 0.23) == (.pass, nil))
    }

    @Test func rightButtonEventsWaitBehindAPendingReplay() {
        var h = candidate()
        #expect(h.event(.rightDown, at: t0) == (.hold(1), nil))
        #expect(h.event(.rightUp, at: t0 + 0.05) == (.hold(2), .replay(through: 2)))
        #expect(h.setPhase(.idle, at: t0 + 0.06) == nil)
        #expect(h.event(.rightDown, at: t0 + 0.07) == (.hold(3), .replay(through: 3)))
        h.replayed(through: 2)
        #expect(h.event(.rightDragged, at: t0 + 0.075) == (.hold(4), .replay(through: 4)))
        #expect(h.event(.rightUp, at: t0 + 0.08) == (.hold(5), .replay(through: 5)))
        h.replayed(through: 5)
        #expect(h.event(.rightDown, at: t0 + 0.2) == (.pass, nil))
        #expect(h.event(.rightUp, at: t0 + 0.21) == (.pass, nil))
    }
}
