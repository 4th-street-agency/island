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
}
