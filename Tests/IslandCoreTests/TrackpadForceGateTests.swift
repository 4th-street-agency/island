import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad force gate") struct TrackpadForceGateTests {
    /// Every edge and corner on, gated, Deep (arms at 500).
    private let gated = TrackpadOptions(volume: true, brightness: true, tapPlayPause: true, tapMute: true,
                                        sensitivity: 1, edgeWidth: 0.08, firmness: .deep, forceGate: true)

    /// One frame; each contact is (id, x, y, pressure).
    private func f(_ t: Double, _ contacts: (Int32, Double, Double, Double)...) -> TrackpadFrame {
        TrackpadFrame(contacts: contacts.map { TrackpadContact(id: $0.0, x: $0.1, y: $0.2, size: 8, pressure: $0.3) },
                      time: t)
    }

    /// Landed on the right edge at y 0.40 and pressed deep there: armed, not yet sliding.
    private func armed(_ options: TrackpadOptions? = nil) -> TrackpadGestureRecognizer {
        var r = TrackpadGestureRecognizer(options: options ?? gated)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        _ = r.handle(f(0.05, (1, 0.96, 0.40, 520)))
        return r
    }

    /// Armed, then slid 0.04 up: engaged.
    private func engaged() -> TrackpadGestureRecognizer {
        var r = armed()
        _ = r.handle(f(0.1, (1, 0.96, 0.44, 120)))
        return r
    }

    @Test func lightTouchInTheEdgeNeverEngages() {
        var r = TrackpadGestureRecognizer(options: gated)
        var out = r.handle(f(0, (1, 0.96, 0.40, 80)))
        for (i, y) in stride(from: 0.42, through: 0.60, by: 0.02).enumerated() {
            out += r.handle(f(0.01 * Double(i + 1), (1, 0.96, y, 80)))
        }
        out += r.handle(f(0.5))
        #expect(out == [])
        #expect(r.holdPhase == .idle)
        #expect(!r.isSliding)
    }

    @Test func deepPressArmsThenSlides() {
        var r = TrackpadGestureRecognizer(options: gated)
        #expect(r.handle(f(0, (1, 0.96, 0.40, 80))) == [])
        #expect(r.handle(f(0.05, (1, 0.96, 0.41, 520))) == [.arm])
        #expect(r.isArmed)
        #expect(r.handle(f(0.08, (1, 0.96, 0.44, 120))) == [])
        #expect(r.handle(f(0.1, (1, 0.96, 0.45, 120))) == [.engage(.right)])
        #expect(r.isSliding)
        #expect(r.handle(f(0.2)) == [.release, .disarm])
        #expect(!r.isArmed)
        #expect(!r.isSliding)
    }

    @Test func armedSlideKeepsGoingAtLightPressure() {
        var r = engaged()
        for (i, y) in [0.50, 0.60, 0.70].enumerated() {
            let out = r.handle(f(0.2 + 0.01 * Double(i), (1, 0.96, y, 50)))
            guard case .slide(.right, let travel)? = out.first, out.count == 1 else {
                Issue.record("unexpected \(out)")
                return
            }
            #expect(abs(travel - (y - 0.44)) < 1e-9)
        }
        #expect(r.isArmed)
    }

    @Test func firmPressDoesNotArmDeep() {
        let frames = [f(0, (1, 0.96, 0.40, 80)), f(0.05, (1, 0.96, 0.40, 450)), f(0.1, (1, 0.96, 0.40, 450))]
        var deep = TrackpadGestureRecognizer(options: gated)
        #expect(frames.flatMap { deep.handle($0) } == [])
        #expect(!deep.isArmed)

        var o = gated
        o.firmness = .firm
        var firm = TrackpadGestureRecognizer(options: o)
        #expect(frames.flatMap { firm.handle($0) } == [.arm])
        #expect(firm.isArmed)
    }

    @Test func movementBeforeArmingBlocks() {
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        #expect(r.handle(f(0.05, (1, 0.96, 0.45, 100))) == [])
        #expect(r.handle(f(0.1, (1, 0.96, 0.45, 600))) == [])
        #expect(r.handle(f(0.15, (1, 0.96, 0.50, 600))) == [])
        #expect(!r.isArmed)
        #expect(r.holdPhase == .idle)
        #expect(r.handle(f(0.2)) == [])
    }

    @Test func smallMovementBeforeArmingStillArms() {
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        #expect(r.handle(f(0.05, (1, 0.96, 0.41, 100))) == [])
        #expect(r.handle(f(0.1, (1, 0.96, 0.41, 600))) == [.arm])
    }

    @Test func deepCornerPressTaps() {
        var r = TrackpadGestureRecognizer(options: gated)
        #expect(r.handle(f(0, (1, 0.05, 0.95, 80))) == [])
        #expect(r.handle(f(0.1, (1, 0.05, 0.95, 600))) == [.arm])
        #expect(r.handle(f(0.3, (1, 0.05, 0.95, 300))) == [])
        #expect(r.handle(f(0.4)) == [.tap(.topLeft), .disarm])

        // A corner square outside the edge band (a tap candidate only) taps the same way.
        var s = TrackpadGestureRecognizer(options: gated)
        _ = s.handle(f(0, (1, 0.90, 0.95, 80)))
        #expect(s.handle(f(0.1, (1, 0.90, 0.95, 600))) == [.arm])
        #expect(s.handle(f(0.4)) == [.tap(.topRight), .disarm])
    }

    @Test func lightCornerTapDoesNothing() {
        var r = TrackpadGestureRecognizer(options: gated)
        #expect(r.handle(f(0, (1, 0.05, 0.95, 80))) == [])
        #expect(r.handle(f(0.1)) == [])

        var s = TrackpadGestureRecognizer(options: gated)
        #expect(s.handle(f(0, (1, 0.90, 0.95, 80))) == [])
        #expect(s.handle(f(0.1)) == [])
    }

    @Test func armedCornerThatMovesDoesNotTap() {
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.05, 0.95, 80)))
        #expect(r.handle(f(0.1, (1, 0.05, 0.95, 600))) == [.arm])
        #expect(r.handle(f(0.2, (1, 0.05, 0.92, 400))) == [])
        #expect(r.handle(f(0.3)) == [.disarm])

        var s = TrackpadGestureRecognizer(options: gated)
        _ = s.handle(f(0, (1, 0.90, 0.95, 80)))
        _ = s.handle(f(0.1, (1, 0.90, 0.95, 600)))
        #expect(s.handle(f(0.2, (1, 0.90, 0.92, 400))) == [])
        #expect(s.handle(f(0.3)) == [.disarm])
    }

    @Test func longArmedCornerHoldDoesNotTap() {
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.05, 0.95, 80)))
        #expect(r.handle(f(0.1, (1, 0.05, 0.95, 600))) == [.arm])
        #expect(r.handle(f(0.6, (1, 0.05, 0.95, 300))) == [])
        #expect(r.handle(f(1.2)) == [.disarm])

        // Within the hold limit it still taps: the 250 ms light tap rule does not apply while gated.
        var s = TrackpadGestureRecognizer(options: gated)
        _ = s.handle(f(0, (1, 0.05, 0.95, 80)))
        _ = s.handle(f(0.1, (1, 0.05, 0.95, 600)))
        #expect(s.handle(f(0.09 + TrackpadGestureRecognizer.forceTapMaxHold)) == [.tap(.topLeft), .disarm])
    }

    @Test func buttonDownIsIgnoredWhileGated() {
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        #expect(r.buttonDown() == [])
        #expect(r.holdPhase == .candidate)
        #expect(r.handle(f(0.05, (1, 0.96, 0.40, 600))) == [.arm])

        var s = engaged()
        #expect(s.buttonDown() == [])
        #expect(s.isSliding)
    }

    @Test func secondFingerWhileArmedStaysArmedUntilAllLift() {
        var r = engaged()
        #expect(r.handle(f(0.2, (1, 0.96, 0.50, 300), (2, 0.5, 0.5, 300))) == [.release])
        #expect(r.isArmed)
        #expect(r.handle(f(0.3, (1, 0.96, 0.60, 300))) == [])
        #expect(r.handle(f(0.4, (1, 0.96, 0.70, 10))) == [])
        #expect(r.isArmed)
        #expect(r.handle(f(0.5)) == [.disarm])
        #expect(!r.isArmed)

        // An armed candidate (not yet sliding) cancels to armed too.
        var c = armed()
        #expect(c.handle(f(0.1, (1, 0.96, 0.40, 600), (2, 0.5, 0.5, 100))) == [])
        #expect(c.isArmed)
        #expect(c.handle(f(0.2)) == [.disarm])
    }

    @Test func holdPhaseFollowsTheGesture() {
        var r = TrackpadGestureRecognizer(options: gated)
        #expect(r.holdPhase == .idle)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        #expect(r.holdPhase == .candidate)
        _ = r.handle(f(0.05, (1, 0.96, 0.40, 600)))
        #expect(r.holdPhase == .armed)
        _ = r.handle(f(0.1, (1, 0.96, 0.44, 300)))
        #expect(r.holdPhase == .armed)
        _ = r.handle(f(0.2))
        #expect(r.holdPhase == .idle)

        var mid = TrackpadGestureRecognizer(options: gated)
        _ = mid.handle(f(0, (1, 0.5, 0.5, 80)))
        #expect(mid.holdPhase == .idle)
        _ = mid.handle(f(0.05, (1, 0.5, 0.5, 600)))
        #expect(mid.holdPhase == .idle)

        var o = gated
        o.forceGate = false
        var u = TrackpadGestureRecognizer(options: o)
        var phases = [u.holdPhase]
        _ = u.handle(f(0, (1, 0.96, 0.40, 600)))
        phases.append(u.holdPhase)
        #expect(u.handle(f(0.05, (1, 0.96, 0.44, 600))) == [.engage(.right)])
        phases.append(u.holdPhase)
        #expect(u.handle(f(0.1)) == [.release])
        phases.append(u.holdPhase)
        #expect(phases == [.idle, .idle, .idle, .idle])
    }

    @Test func watchdogDisarms() {
        // An armed candidate is kept past the candidate watchdog, then disarmed by the slide watchdog.
        var r = armed()
        #expect(r.tick(now: 0.5) == [])
        #expect(r.isArmed)
        #expect(r.tick(now: 0.05 + TrackpadGestureRecognizer.slideWatchdog + 0.01) == [.disarm])
        #expect(!r.isArmed)
        #expect(r.holdPhase == .idle)

        var s = engaged()
        #expect(s.tick(now: 1.0) == [])
        #expect(s.tick(now: 0.1 + TrackpadGestureRecognizer.slideWatchdog + 0.01) == [.release, .disarm])
        #expect(!s.isArmed)
        #expect(!s.isSliding)

        // Armed but inert (cancelled by a second finger) disarms too.
        var b = engaged()
        _ = b.handle(f(0.2, (1, 0.96, 0.50, 300), (2, 0.5, 0.5, 300)))
        #expect(b.tick(now: 0.2 + TrackpadGestureRecognizer.slideWatchdog + 0.01) == [.disarm])
        #expect(!b.isArmed)
    }

    @Test func resetDisarms() {
        var r = armed()
        #expect(r.reset() == [.disarm])
        #expect(r.holdPhase == .idle)
        #expect(r.reset() == [])

        var s = engaged()
        #expect(s.reset() == [.release, .disarm])
        #expect(!s.isSliding)
        #expect(!s.isArmed)

        var c = TrackpadGestureRecognizer(options: gated)
        _ = c.handle(f(0, (1, 0.96, 0.40, 80)))
        #expect(c.reset() == [])
        #expect(c.holdPhase == .idle)
    }

    @Test func turningTheEdgeOffWhileArmedReleasesButStaysArmed() {
        var r = engaged()
        var o = gated
        o.volume = false
        #expect(r.update(options: o) == [.release])
        #expect(r.isArmed)
        #expect(r.handle(f(0.2, (1, 0.96, 0.60, 300))) == [])
        #expect(r.handle(f(0.3)) == [.disarm])

        // An armed candidate whose zone goes off stays armed and inert until lift.
        var c = armed()
        #expect(c.update(options: o) == [])
        #expect(c.isArmed)
        #expect(c.handle(f(0.1, (1, 0.96, 0.50, 300))) == [])
        #expect(c.handle(f(0.2)) == [.disarm])
    }

    // MARK: Rules beyond the plan's list

    @Test func sidewaysAfterArmingStaysArmedAndInert() {
        var r = armed()
        #expect(r.handle(f(0.1, (1, 0.91, 0.40, 300))) == [])
        #expect(r.isArmed)
        #expect(r.handle(f(0.2, (1, 0.91, 0.60, 300))) == [])
        #expect(!r.isSliding)
        #expect(r.handle(f(0.3)) == [.disarm])
    }

    @Test func pressureUnderTheFloorDisarmsLikeALift() {
        var r = engaged()
        #expect(r.handle(f(0.2, (1, 0.96, 0.50, 20))) == [.release, .disarm])
        #expect(!r.isArmed)
        // The finger is still down: nothing starts again until it lifts.
        #expect(r.handle(f(0.3, (1, 0.96, 0.50, 600))) == [])
        #expect(r.handle(f(0.4)) == [])

        var c = TrackpadGestureRecognizer(options: gated)
        _ = c.handle(f(0, (1, 0.05, 0.95, 80)))
        _ = c.handle(f(0.1, (1, 0.05, 0.95, 600)))
        #expect(c.handle(f(0.3, (1, 0.05, 0.95, 10))) == [.tap(.topLeft), .disarm])
        #expect(c.handle(f(0.35)) == [])
    }

    @Test func slideTravelIsMeasuredFromTheArmPoint() {
        // Landed at 0.40, moved 0.03 (under the pointer motion limit), armed at 0.43: 0.04 more is needed.
        var r = TrackpadGestureRecognizer(options: gated)
        _ = r.handle(f(0, (1, 0.96, 0.40, 80)))
        _ = r.handle(f(0.05, (1, 0.96, 0.43, 100)))
        #expect(r.handle(f(0.1, (1, 0.96, 0.43, 600))) == [.arm])
        #expect(r.handle(f(0.15, (1, 0.96, 0.46, 300))) == [])
        #expect(r.handle(f(0.2, (1, 0.96, 0.47, 300))) == [.engage(.right)])
        let out = r.handle(f(0.25, (1, 0.96, 0.57, 300)))
        guard case .slide(.right, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - 0.10) < 1e-9)
    }
}
