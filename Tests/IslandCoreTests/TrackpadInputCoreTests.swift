import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad input core") struct TrackpadInputCoreTests {
    /// Every edge and corner on, gated, Deep (arms at 500).
    private let gated = TrackpadOptions(volume: true, brightness: true, tapPlayPause: true, tapMute: true,
                                        sensitivity: 1, edgeWidth: 0.08, firmness: .deep, forceGate: true)
    private let t0: TimeInterval = 10

    /// One contact as (id, x, y, pressure).
    private func c(_ id: Int32, _ x: Double, _ y: Double, _ pressure: Double) -> TrackpadContact {
        TrackpadContact(id: id, x: x, y: y, size: 8, pressure: pressure)
    }

    /// Landed lightly on the right edge at y 0.40, then the first level click came down and was held as 1.
    private func heldDown() -> TrackpadInputCore {
        var core = TrackpadInputCore(options: gated)
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 80)], time: t0) == nil)
        #expect(core.pointer(.leftDown, at: t0 + 0.01) == (.hold(1), nil))
        return core
    }

    /// Held down, then pressed deep: armed, the down dropped, the arm taken from the outbox.
    private func armed() -> TrackpadInputCore {
        var core = heldDown()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600)], time: t0 + 0.05) == .drop(through: 1))
        #expect(core.takeActions() == [.arm])
        return core
    }

    @Test func landingThenClickIsHeld() {
        let core = heldDown()
        #expect(core.holdPhase == .candidate)
        #expect(core.holdDeadline == t0 + 0.01 + TrackpadEventHold.maxHold)
        #expect(!core.holdsPointer)
    }

    @Test func armingDropsTheClickAndQueuesArm() {
        var core = heldDown()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600)], time: t0 + 0.05) == .drop(through: 1))
        #expect(core.takeActions() == [.arm])
        #expect(core.takeActions() == [])
        #expect(core.holdsPointer)
        #expect(core.holdDeadline == nil)
        // While armed the pointer and the click's up are swallowed.
        #expect(core.pointer(.moved, at: t0 + 0.06) == (.swallow, nil))
        #expect(core.pointer(.leftUp, at: t0 + 0.07) == (.swallow, nil))
    }

    @Test func liftDisarmsAndReplaysNothing() {
        var core = armed()
        #expect(core.holdsPointer)
        #expect(core.frame(device: 0, contacts: [], time: t0 + 0.2) == nil)
        #expect(core.takeActions() == [.disarm])
        #expect(!core.holdsPointer)
        #expect(core.holdPhase == .idle)
        // The next click passes.
        #expect(core.pointer(.leftDown, at: t0 + 0.3) == (.pass, nil))
    }

    @Test func slideActionsQueueInOrder() {
        var core = armed()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.44, 120)], time: t0 + 0.1) == nil)
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.50, 120)], time: t0 + 0.12) == nil)
        #expect(core.frame(device: 0, contacts: [], time: t0 + 0.2) == nil)
        let actions = core.takeActions()
        guard actions.count == 4 else {
            Issue.record("expected engage, slide, release, disarm; got \(actions)")
            return
        }
        #expect(actions[0] == .engage(.right))
        guard case .slide(.right, let travel) = actions[1] else {
            Issue.record("expected a slide, got \(actions[1])")
            return
        }
        #expect(abs(travel - 0.06) < 1e-9)
        #expect(Array(actions[2...]) == [.release, .disarm])
    }

    @Test func pointerMotionBeforeArmingReplays() {
        var core = heldDown()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.45, 100)], time: t0 + 0.05) == .replay(through: 1))
        #expect(core.takeActions() == [])
        #expect(core.holdPhase == .idle)
        // The click's up follows its replayed down.
        core.replayed(through: 1)
        #expect(core.pointer(.leftUp, at: t0 + 0.1) == (.pass, nil))
    }

    @Test func aQuickClickReplaysWhenItsUpArrives() {
        var core = heldDown()
        #expect(core.pointer(.leftUp, at: t0 + 0.08) == (.hold(2), .replay(through: 2)))
    }

    @Test func theDeadlineReplaysTheHeldClick() {
        var core = heldDown()
        #expect(core.expireHold(now: t0 + 0.2) == nil)
        #expect(core.expireHold(now: t0 + 0.01 + TrackpadEventHold.maxHold) == .replay(through: 1))
        #expect(core.holdDeadline == nil)
    }

    @Test func aFrameAfterTheDeadlineReplaysToo() {
        var core = heldDown()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 90)], time: t0 + 0.3) == .replay(through: 1))
    }

    @Test func flushReplaysTheHeldClick() {
        var core = heldDown()
        #expect(core.flushHold() == .replay(through: 1))
        #expect(core.flushHold() == nil)
    }

    @Test func twoDevicesStillMerge() {
        var core = TrackpadInputCore(options: gated)
        #expect(core.frame(device: 1, contacts: [c(1, 0.96, 0.40, 80)], time: t0) == nil)
        #expect(core.holdPhase == .candidate)
        #expect(core.frame(device: 2, contacts: [c(1, 0.50, 0.50, 80)], time: t0 + 0.01) == nil)
        #expect(core.holdPhase == .idle)
        // Pressing deep with the other pad's finger still down never arms.
        #expect(core.frame(device: 1, contacts: [c(1, 0.96, 0.40, 600)], time: t0 + 0.02) == nil)
        #expect(core.takeActions() == [])
        #expect(core.pointer(.leftDown, at: t0 + 0.03) == (.pass, nil))
    }

    @Test func resetFlushesAndDisarms() {
        var armedCore = armed()
        #expect(armedCore.reset() == nil)
        #expect(armedCore.takeActions() == [.disarm])
        #expect(!armedCore.holdsPointer)

        var candidate = heldDown()
        #expect(candidate.reset() == .replay(through: 1))
        #expect(candidate.takeActions() == [])
        #expect(candidate.holdPhase == .idle)
    }

    @Test func resetForgetsTheMergedPads() {
        var core = TrackpadInputCore(options: gated)
        _ = core.frame(device: 2, contacts: [c(1, 0.50, 0.50, 80)], time: t0)
        _ = core.reset()
        // Without the reset the other pad's finger would still cancel this landing.
        #expect(core.frame(device: 1, contacts: [c(1, 0.96, 0.40, 80)], time: t0 + 0.1) == nil)
        #expect(core.holdPhase == .candidate)
    }

    @Test func tickDisarmsASilentArmedPress() {
        var core = armed()
        #expect(core.tick(now: t0 + 0.05 + TrackpadGestureRecognizer.slideWatchdog + 0.1) == nil)
        #expect(core.takeActions() == [.disarm])
        #expect(!core.holdsPointer)
    }

    @Test func tickDropsASilentCandidateAndReplays() {
        var core = heldDown()
        // The candidate watchdog (0.3 s) passes after the hold deadline, so the deadline replays first.
        #expect(core.tick(now: t0 + 0.4) == .replay(through: 1))
        #expect(core.holdPhase == .idle)
    }

    @Test func turningTheGateOffReplaysAHeldClick() {
        var core = heldDown()
        var ungated = gated
        ungated.forceGate = false
        #expect(core.update(options: ungated) == .replay(through: 1))
        #expect(core.holdPhase == .idle)
    }

    @Test func ungatedNeverHolds() {
        var ungated = gated
        ungated.forceGate = false
        var core = TrackpadInputCore(options: ungated)
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 80)], time: t0) == nil)
        #expect(core.pointer(.leftDown, at: t0 + 0.01) == (.pass, nil))
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.45, 80)], time: t0 + 0.05) == nil)
        #expect(core.takeActions() == [.engage(.right)])
        #expect(core.holdsPointer)
    }

    @Test func buttonDownDoesNothingWhileGated() {
        var core = heldDown()
        core.buttonDown()
        #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600)], time: t0 + 0.05) == .drop(through: 1))
        #expect(core.takeActions() == [.arm])
    }

    // MARK: - Window layouts

    /// `gated` with the two finger layout on.
    private var withLayouts: TrackpadOptions {
        var o = gated
        o.layoutTwo = true
        return o
    }

    /// Two contacts mid pad (x 0.4 and 0.5, away from every edge and corner) at y 0.5 plus `dy`.
    private func two(_ pressure: Double, dy: Double = 0) -> [TrackpadContact] {
        [c(1, 0.40, 0.50 + dy, pressure), c(2, 0.50, 0.50 + dy, pressure)]
    }

    /// One clean two finger press: land light at `t`, deep at `t + 0.12`, lift at `t + 0.3`. Nothing is held.
    private func layoutPress(_ core: inout TrackpadInputCore, at t: TimeInterval) {
        #expect(core.frame(device: 0, contacts: two(80), time: t) == nil)
        #expect(core.frame(device: 0, contacts: two(600), time: t + 0.12) == nil)
        #expect(core.frame(device: 0, contacts: [], time: t + 0.3) == nil)
    }

    /// Two fingers resting light, then a two finger click (a right click) held as 1.
    private func heldRightClick(_ options: TrackpadOptions? = nil) -> TrackpadInputCore {
        var core = TrackpadInputCore(options: options ?? withLayouts)
        #expect(core.frame(device: 0, contacts: two(80), time: t0) == nil)
        #expect(core.holdPhase == .candidate)
        #expect(core.pointer(.rightDown, at: t0 + 0.01) == (.hold(1), nil))
        return core
    }

    @Test func twoFingerDoubleDeepPressQueuesTheLayout() {
        var core = TrackpadInputCore(options: withLayouts)
        layoutPress(&core, at: t0)
        layoutPress(&core, at: t0 + 0.5)
        #expect(core.takeActions() == [.arm, .disarm, .arm, .layout(.two), .disarm])
        #expect(core.holdPhase == .idle)
        #expect(!core.holdsPointer)
    }

    @Test func twoFingerClickIsHeldThenDroppedOnArm() {
        var core = heldRightClick()
        #expect(core.frame(device: 0, contacts: two(600), time: t0 + 0.12) == .drop(through: 1))
        #expect(core.takeActions() == [.arm])
        #expect(core.holdPhase == .armed)
        #expect(core.holdDeadline == nil)
        #expect(core.pointer(.rightUp, at: t0 + 0.15) == (.swallow, nil))
        #expect(core.pointer(.moved, at: t0 + 0.16) == (.swallow, nil))
    }

    @Test func twoFingerClickWithoutArmingReplaysAtItsUp() {
        var core = heldRightClick()
        #expect(core.pointer(.rightUp, at: t0 + 0.08) == (.hold(2), .replay(through: 2)))
        core.replayed(through: 2)
        #expect(core.frame(device: 0, contacts: [], time: t0 + 0.1) == nil)
        #expect(core.takeActions() == [])
        #expect(core.pointer(.rightDown, at: t0 + 0.2) == (.pass, nil))
    }

    @Test func twoFingerScrollReplaysAHeldRightClick() {
        var core = heldRightClick()
        #expect(core.frame(device: 0, contacts: two(80, dy: 0.05), time: t0 + 0.05) == .replay(through: 1))
        #expect(core.holdPhase == .idle)
        #expect(core.takeActions() == [])
        // The click's up follows its replayed down, and deep pressing the scroll never arms.
        core.replayed(through: 1)
        #expect(core.pointer(.rightUp, at: t0 + 0.06) == (.pass, nil))
        #expect(core.frame(device: 0, contacts: two(600, dy: 0.05), time: t0 + 0.2) == nil)
        #expect(core.takeActions() == [])
    }

    @Test func edgeArmedPressNeverArmsALayout() {
        var core = TrackpadInputCore(options: withLayouts)
        for t in [t0, t0 + 0.5] {
            #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600)], time: t) == nil)
            #expect(core.takeActions() == [.arm])
            // A second finger inside the layout land window, then both deep once it has closed.
            #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600), c(2, 0.50, 0.50, 600)],
                               time: t + 0.02) == nil)
            #expect(core.frame(device: 0, contacts: [c(1, 0.96, 0.40, 600), c(2, 0.50, 0.50, 600)],
                               time: t + 0.12) == nil)
            #expect(core.takeActions() == [])
            #expect(core.holdPhase == .armed)
            #expect(core.frame(device: 0, contacts: [c(2, 0.50, 0.50, 600)], time: t + 0.2) == nil)
            #expect(core.frame(device: 0, contacts: [], time: t + 0.3) == nil)
            #expect(core.takeActions() == [.disarm])
        }
    }

    @Test func oneFingerClickOnThePadBodyPasses() {
        var core = TrackpadInputCore(options: withLayouts)
        #expect(core.frame(device: 0, contacts: [c(1, 0.50, 0.50, 80)], time: t0) == nil)
        #expect(core.holdPhase == .idle)
        #expect(core.pointer(.leftDown, at: t0 + 0.01) == (.pass, nil))
        #expect(core.pointer(.leftUp, at: t0 + 0.05) == (.pass, nil))
    }

    @Test func holdsPointerWhileALayoutPressIsArmed() {
        var core = TrackpadInputCore(options: withLayouts)
        #expect(core.frame(device: 0, contacts: two(80), time: t0) == nil)
        #expect(!core.holdsPointer)
        #expect(core.frame(device: 0, contacts: two(600), time: t0 + 0.12) == nil)
        #expect(core.holdsPointer)
        #expect(core.holdPhase == .armed)
        #expect(core.frame(device: 0, contacts: [], time: t0 + 0.3) == nil)
        #expect(!core.holdsPointer)
        #expect(core.takeActions() == [.arm, .disarm])
    }

    @Test func resetDisarmsALayoutPress() {
        var core = TrackpadInputCore(options: withLayouts)
        #expect(core.frame(device: 0, contacts: two(80), time: t0) == nil)
        #expect(core.frame(device: 0, contacts: two(600), time: t0 + 0.12) == nil)
        #expect(core.takeActions() == [.arm])
        #expect(core.reset() == nil)
        #expect(core.takeActions() == [.disarm])
        #expect(!core.holdsPointer)
        #expect(core.holdPhase == .idle)

        var candidate = heldRightClick()
        #expect(candidate.reset() == .replay(through: 1))
        #expect(candidate.holdPhase == .idle)
    }

    @Test func resetForgetsAWaitingFirstPress() {
        var core = TrackpadInputCore(options: withLayouts)
        layoutPress(&core, at: t0)
        _ = core.reset()
        layoutPress(&core, at: t0 + 0.5)
        #expect(core.takeActions() == [.arm, .disarm, .arm, .disarm])
    }

    @Test func tickDisarmsASilentLayoutPress() {
        var core = TrackpadInputCore(options: withLayouts)
        #expect(core.frame(device: 0, contacts: two(80), time: t0) == nil)
        #expect(core.frame(device: 0, contacts: two(600), time: t0 + 0.12) == nil)
        #expect(core.takeActions() == [.arm])
        #expect(core.tick(now: t0 + 0.12 + TrackpadGestureRecognizer.slideWatchdog + 0.1) == nil)
        #expect(core.takeActions() == [.disarm])
        #expect(!core.holdsPointer)
    }

    @Test func turningLayoutsOffReplaysAHeldRightClick() {
        var core = heldRightClick()
        #expect(core.update(options: gated) == .replay(through: 1))
        #expect(core.holdPhase == .idle)
    }

    @Test func layoutsWorkWithEveryEdgeOff() {
        let options = TrackpadOptions(volume: false, brightness: false, tapPlayPause: false, tapMute: false,
                                      sensitivity: 1, edgeWidth: 0.08, firmness: .deep, forceGate: true,
                                      layoutTwo: true)
        var core = heldRightClick(options)
        #expect(core.frame(device: 0, contacts: two(600), time: t0 + 0.12) == .drop(through: 1))
        #expect(core.frame(device: 0, contacts: [], time: t0 + 0.3) == nil)
        layoutPress(&core, at: t0 + 0.5)
        #expect(core.takeActions() == [.arm, .disarm, .arm, .layout(.two), .disarm])
    }
}
