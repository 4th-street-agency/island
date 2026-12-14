import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad recognizer") struct TrackpadRecognizerTests {
    /// Ungated: these tests pin the recognizer without the force gate (`TrackpadForceGateTests` covers the gate).
    private let allOn = TrackpadOptions(volume: true, brightness: true, tapPlayPause: true, tapMute: true,
                                        sensitivity: 1, edgeWidth: 0.08, forceGate: false)
    /// The shipped defaults without the force gate.
    private let ungatedDefaults: TrackpadOptions = {
        var o = TrackpadOptions.defaults
        o.forceGate = false
        return o
    }()

    private func f(_ t: Double, _ contacts: (Int32, Double, Double)...) -> TrackpadFrame {
        TrackpadFrame(contacts: contacts.map { TrackpadContact(id: $0.0, x: $0.1, y: $0.2, size: 8) }, time: t)
    }

    private func engaged() -> TrackpadGestureRecognizer {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        _ = r.handle(f(0.01, (1, 0.96, 0.44)))
        return r
    }

    @Test func slideEngagesAfterVerticalTravel() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.96, 0.40))) == [])
        #expect(r.handle(f(0.01, (1, 0.96, 0.43))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.44))) == [.engage(.right)])
        #expect(r.isSliding)
        let out = r.handle(f(0.03, (1, 0.96, 0.50)))
        guard case .slide(.right, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - 0.06) < 1e-9)
    }

    @Test func horizontalDriftBeforeEngageCancels() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.4)))
        #expect(r.handle(f(0.01, (1, 0.90, 0.42))) == [])
        #expect(r.handle(f(0.02, (1, 0.90, 0.6))) == [])
        #expect(!r.isSliding)
    }

    @Test func slideKeepsTheFingerOutsideTheZone() {
        var r = engaged()
        let out = r.handle(f(0.05, (1, 0.5, 0.7)))
        guard case .slide(.right, let travel)? = out.first else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - 0.26) < 1e-9)
    }

    @Test func liftReleases() {
        var r = engaged()
        #expect(r.handle(f(0.05)) == [.release])
        #expect(!r.isSliding)
    }

    @Test func landingOutsideNeverEngages() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.5, 0.4))) == [])
        #expect(r.handle(f(0.01, (1, 0.96, 0.7))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.8))) == [])
        #expect(!r.isSliding)
    }

    // MARK: Landing anywhere along the edge (no dead zone at the ends, 2026-12-13 live bug)

    /// Lands at `y`, then moves 0.04 toward the middle: the first `.engage` must come on the second frame.
    private func engagesFromTheEnd(_ options: TrackpadOptions, x: Double, y: Double) -> [TrackpadAction] {
        var r = TrackpadGestureRecognizer(options: options)
        let toward = y < 0.5 ? 0.04 : -0.04
        var out = r.handle(f(0, (1, x, y)))
        out += r.handle(f(0.01, (1, x, y + toward)))
        out += r.handle(f(0.02, (1, x, y + 2 * toward)))
        out += r.handle(f(0.03))
        return out
    }

    @Test func landingAtTheEndsOfEitherEdgeSlides() {
        for options in [ungatedDefaults, allOn] {
            for y in [0.05, 0.95, 0.0, 1.0] {
                let right = engagesFromTheEnd(options, x: 0.96, y: y)
                #expect(right.first == .engage(.right), "right edge, y \(y), corners \(options.tapMute)")
                #expect(right.last == .release)
                #expect(!right.contains { if case .tap = $0 { return true }; return false })
                let left = engagesFromTheEnd(options, x: 0.04, y: y)
                #expect(left.first == .engage(.left), "left edge, y \(y), corners \(options.tapPlayPause)")
                #expect(left.last == .release)
                #expect(!left.contains { if case .tap = $0 { return true }; return false })
            }
        }
    }

    @Test func bottomLandingSlidesUpTheWholeEdge() {
        // The probe's real slide: x near 0, landing at y 0, all the way up.
        var r = TrackpadGestureRecognizer(options: ungatedDefaults)
        #expect(r.handle(f(0, (1, 0.0, 0.0))) == [])
        #expect(r.handle(f(0.01, (1, 0.001, 0.008))) == [])
        #expect(r.handle(f(0.02, (1, 0.001, 0.080))) == [.engage(.left)])
        #expect(r.handle(f(0.03, (1, 0.003, 0.173))).count == 1)
        #expect(r.isSliding)
    }

    @Test func cornerLandingInsideTheBandTaps() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.04, 0.95))) == [])
        #expect(r.handle(f(0.1, (1, 0.045, 0.955))) == [])
        #expect(r.handle(f(0.2)) == [.tap(.topLeft)])

        var s = TrackpadGestureRecognizer(options: allOn)
        _ = s.handle(f(0, (1, 0.97, 0.97)))
        #expect(s.handle(f(0.1)) == [.tap(.topRight)])
    }

    @Test func cornerLandingInsideTheBandThenSlideIsASlideNotATap() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.04, 0.95))) == [])
        #expect(r.handle(f(0.01, (1, 0.04, 0.91))) == [.engage(.left)])
        let out = r.handle(f(0.02, (1, 0.04, 0.80)))
        guard case .slide(.left, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - -0.11) < 1e-9)
        // A quick lift after the slide is a release, never a tap.
        #expect(r.handle(f(0.05)) == [.release])
    }

    @Test func cornerLandingInsideTheBandThatMovesTooFarForATapButNotASlideDoesNothing() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.04, 0.95)))
        #expect(r.handle(f(0.05, (1, 0.04, 0.925))) == [])
        #expect(r.handle(f(0.1)) == [])
    }

    @Test func cornerLandingOutsideTheBandNeverSlides() {
        // x 0.10 is in the 0.12 corner square but outside the 0.08 edge band: a tap candidate only.
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.10, 0.95))) == [])
        #expect(r.handle(f(0.01, (1, 0.10, 0.91))) == [])
        #expect(r.handle(f(0.02, (1, 0.10, 0.80))) == [])
        #expect(!r.isSliding)
        #expect(r.handle(f(0.03)) == [])

        var s = TrackpadGestureRecognizer(options: allOn)
        _ = s.handle(f(0, (1, 0.10, 0.95)))
        #expect(s.handle(f(0.1)) == [.tap(.topLeft)])
    }

    @Test func edgeOffCornerOnStaysATapCandidate() {
        var o = allOn
        o.brightness = false
        var r = TrackpadGestureRecognizer(options: o)
        _ = r.handle(f(0, (1, 0.04, 0.95)))
        #expect(r.handle(f(0.01, (1, 0.04, 0.91))) == [])
        #expect(r.handle(f(0.02, (1, 0.04, 0.80))) == [])
        #expect(!r.isSliding)
        #expect(r.handle(f(0.03)) == [])

        var s = TrackpadGestureRecognizer(options: o)
        _ = s.handle(f(0, (1, 0.04, 0.95)))
        #expect(s.handle(f(0.1)) == [.tap(.topLeft)])
    }

    @Test func cornerOffEdgeOnSlidesFromTheCornerSquare() {
        var o = allOn
        o.tapPlayPause = false
        var r = TrackpadGestureRecognizer(options: o)
        _ = r.handle(f(0, (1, 0.04, 0.95)))
        #expect(r.handle(f(0.01, (1, 0.04, 0.91))) == [.engage(.left)])

        // And a quick lift there is not a tap.
        var s = TrackpadGestureRecognizer(options: o)
        _ = s.handle(f(0, (1, 0.04, 0.95)))
        #expect(s.handle(f(0.1)) == [])
    }

    @Test func turningTheCornerOffKeepsTheSlide() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.04, 0.95)))
        var o = allOn
        o.tapPlayPause = false
        #expect(r.update(options: o) == [])
        #expect(r.handle(f(0.01, (1, 0.04, 0.91))) == [.engage(.left)])
    }

    @Test func turningTheEdgeOffKeepsTheTap() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.04, 0.95)))
        var o = allOn
        o.brightness = false
        #expect(r.update(options: o) == [])
        #expect(r.handle(f(0.1)) == [.tap(.topLeft)])
    }

    @Test func secondContactCancelsAndBlocksUntilAllLift() {
        var r = engaged()
        #expect(r.handle(f(0.05, (1, 0.96, 0.5), (2, 0.5, 0.5))) == [.release])
        #expect(r.handle(f(0.06, (1, 0.96, 0.6))) == [])
        #expect(r.handle(f(0.07, (1, 0.96, 0.7))) == [])
        #expect(r.handle(f(0.08)) == [])
        #expect(r.handle(f(0.09, (3, 0.96, 0.40))) == [])
        #expect(r.handle(f(0.10, (3, 0.96, 0.44))) == [.engage(.right)])
    }

    @Test func secondContactBeforeEngageCancelsQuietly() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.4)))
        #expect(r.handle(f(0.01, (1, 0.96, 0.42), (2, 0.5, 0.5))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.6))) == [])
    }

    @Test func palmContactIsIgnored() {
        var r = TrackpadGestureRecognizer(options: allOn)
        let palm = { (y: Double) in TrackpadFrame(contacts: [TrackpadContact(id: 1, x: 0.96, y: y, size: 20)], time: y) }
        #expect(r.handle(palm(0.4)) == [])
        #expect(r.handle(palm(0.5)) == [])
        #expect(r.handle(palm(0.6)) == [])
    }

    @Test func palmAndFingerCancel() {
        var r = TrackpadGestureRecognizer(options: allOn)
        let both = { (y: Double) in
            TrackpadFrame(contacts: [TrackpadContact(id: 1, x: 0.96, y: y, size: 8),
                                     TrackpadContact(id: 2, x: 0.5, y: 0.1, size: 22)], time: y)
        }
        #expect(r.handle(both(0.4)) == [])
        #expect(r.handle(both(0.5)) == [])
        #expect(r.handle(both(0.6)) == [])
    }

    @Test func tapFires() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        _ = r.handle(f(0.1, (1, 0.06, 0.95)))
        #expect(r.handle(f(0.2)) == [.tap(.topLeft)])
    }

    @Test func slowTapIsNoTap() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        _ = r.handle(f(0.1, (1, 0.05, 0.95)))
        #expect(r.handle(f(0.26)) == [])
    }

    @Test func movedTapIsNoTap() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.95, 0.95)))
        _ = r.handle(f(0.05, (1, 0.95, 0.92)))
        #expect(r.handle(f(0.1)) == [])
    }

    @Test func tapWithSecondContactIsNoTap() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        _ = r.handle(f(0.05, (1, 0.05, 0.95), (2, 0.5, 0.5)))
        #expect(r.handle(f(0.1, (1, 0.05, 0.95))) == [])
        #expect(r.handle(f(0.15)) == [])
    }

    @Test func disabledCornerIgnored() {
        var o = allOn
        o.tapMute = false
        var r = TrackpadGestureRecognizer(options: o)
        _ = r.handle(f(0, (1, 0.95, 0.95)))
        #expect(r.handle(f(0.1)) == [])
    }

    @Test func buttonDownCancelsCandidateAndReleasesSlide() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.4)))
        #expect(r.buttonDown() == [])
        #expect(r.handle(f(0.01, (1, 0.96, 0.5))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.6))) == [])
        var s = engaged()
        #expect(s.buttonDown() == [.release])
        #expect(!s.isSliding)
    }

    @Test func aSilentSlideReleasesAfterTheSlideWatchdog() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0.9, (1, 0.96, 0.40)))
        _ = r.handle(f(1.0, (1, 0.96, 0.44)))
        #expect(r.isSliding)
        // A finger held still mid slide may send no frames; a pause shorter than the slide watchdog keeps the slide.
        #expect(r.tick(now: 1.31) == [])
        #expect(r.tick(now: 2.4) == [])
        #expect(r.isSliding)
        #expect(r.tick(now: 2.51) == [.release])
        #expect(!r.isSliding)
        #expect(r.tick(now: 3.0) == [])
    }

    @Test func slideResumesAfterAPauseShorterThanTheWatchdog() {
        var r = engaged()
        #expect(r.tick(now: 1.0) == [])
        let out = r.handle(f(1.1, (1, 0.96, 0.54)))
        guard case .slide(.right, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - 0.10) < 1e-9)
    }

    // MARK: Diagonal motion near an edge

    @Test func diagonalBandNeverEngages() {
        // dx at the engage check is at least half of dy, yet under the travel threshold: the audit's example.
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.96, 0.40))) == [])
        #expect(r.handle(f(0.01, (1, 0.935, 0.44))) == [])
        #expect(r.handle(f(0.02, (1, 0.93, 0.47))) == [])
        #expect(r.handle(f(0.03, (1, 0.93, 0.60))) == [])
        #expect(r.handle(f(0.04, (1, 0.93, 0.80))) == [])
        #expect(!r.isSliding)
    }

    @Test func diagonalBlocksUntilTheFingerLifts() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        _ = r.handle(f(0.01, (1, 0.935, 0.44)))
        _ = r.handle(f(0.02, (1, 0.96, 0.44)))
        #expect(r.handle(f(0.03, (1, 0.96, 0.50))) == [])
        #expect(r.handle(f(0.04)) == [])
        _ = r.handle(f(0.05, (2, 0.96, 0.40)))
        #expect(r.handle(f(0.06, (2, 0.96, 0.44))) == [.engage(.right)])
    }

    @Test func horizontalExcursionThenBackStillBlocks() {
        // Out 0.035 sideways (under the travel threshold), back to the edge, then straight up: never a slide.
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.96, 0.40))) == [])
        #expect(r.handle(f(0.01, (1, 0.925, 0.41))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.42))) == [])
        #expect(r.handle(f(0.03, (1, 0.96, 0.44))) == [])
        #expect(r.handle(f(0.04, (1, 0.96, 0.60))) == [])
        #expect(!r.isSliding)
    }

    @Test func smallJitterStillEngages() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        #expect(r.handle(f(0.01, (1, 0.97, 0.42))) == [])
        #expect(r.handle(f(0.02, (1, 0.955, 0.44))) == [.engage(.right)])
    }

    @Test func pureHorizontalMotionBlocks() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        #expect(r.handle(f(0.01, (1, 0.92, 0.40))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.40))) == [])
        #expect(r.handle(f(0.03, (1, 0.96, 0.60))) == [])
        #expect(!r.isSliding)
    }

    // MARK: Edges, directions and other inputs

    @Test func leftEdgeSlides() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.04, 0.40))) == [])
        #expect(r.handle(f(0.01, (1, 0.04, 0.44))) == [.engage(.left)])
        let out = r.handle(f(0.02, (1, 0.05, 0.50)))
        guard case .slide(.left, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - 0.06) < 1e-9)
        #expect(r.handle(f(0.03)) == [.release])
    }

    @Test func downwardSlideHasNegativeTravel() {
        var r = TrackpadGestureRecognizer(options: allOn)
        #expect(r.handle(f(0, (1, 0.96, 0.60))) == [])
        #expect(r.handle(f(0.01, (1, 0.96, 0.56))) == [.engage(.right)])
        let out = r.handle(f(0.02, (1, 0.96, 0.40)))
        guard case .slide(.right, let travel)? = out.first, out.count == 1 else {
            Issue.record("unexpected \(out)")
            return
        }
        #expect(abs(travel - -0.16) < 1e-9)
    }

    @Test func buttonDownCancelsATapCandidate() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        #expect(r.buttonDown() == [])
        #expect(r.handle(f(0.1)) == [])
        // Lifted, so the next tap counts.
        _ = r.handle(f(0.2, (1, 0.05, 0.95)))
        #expect(r.handle(f(0.3)) == [.tap(.topLeft)])
    }

    @Test func tickDropsASilentSlideCandidate() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        #expect(r.tick(now: 0.2) == [])
        #expect(r.tick(now: 0.31) == [])
        // The candidate is gone, so the finger lands again at 0.44 and has not travelled.
        #expect(r.handle(f(0.32, (1, 0.96, 0.44))) == [])
        #expect(r.handle(f(0.33, (1, 0.96, 0.48))) == [.engage(.right)])
    }

    @Test func tickKeepsACandidateBeforeTheWatchdog() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        #expect(r.tick(now: 0.29) == [])
        #expect(r.handle(f(0.295, (1, 0.96, 0.44))) == [.engage(.right)])
    }

    @Test func tickDropsASilentTapCandidate() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        #expect(r.tick(now: 0.31) == [])
        // Frames resume: a fresh landing at 0.35, so a lift soon after is a tap.
        _ = r.handle(f(0.35, (1, 0.05, 0.95)))
        #expect(r.handle(f(0.4)) == [.tap(.topLeft)])

        var s = TrackpadGestureRecognizer(options: allOn)
        _ = s.handle(f(0, (1, 0.05, 0.95)))
        #expect(s.tick(now: 0.2) == [])
        #expect(s.handle(f(0.22)) == [.tap(.topLeft)])
    }

    @Test func disablingTheCandidateEdgeCancelsIt() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.40)))
        var o = allOn
        o.volume = false
        #expect(r.update(options: o) == [])
        #expect(r.handle(f(0.01, (1, 0.96, 0.44))) == [])
        #expect(r.handle(f(0.02, (1, 0.96, 0.60))) == [])
        #expect(!r.isSliding)
    }

    @Test func disablingTheCandidateCornerCancelsIt() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.05, 0.95)))
        var o = allOn
        o.tapPlayPause = false
        #expect(r.update(options: o) == [])
        #expect(r.handle(f(0.1)) == [])
    }

    @Test func disablingTheActiveEdgeReleases() {
        var r = engaged()
        var o = allOn
        o.volume = false
        #expect(r.update(options: o) == [.release])
        #expect(!r.isSliding)

        var s = engaged()
        var b = allOn
        b.brightness = false
        #expect(s.update(options: b) == [])
        #expect(s.isSliding)
    }

    @Test func resetReleasesOnlyWhenSliding() {
        var r = engaged()
        #expect(r.reset() == [.release])
        #expect(r.reset() == [])
        var c = TrackpadGestureRecognizer(options: allOn)
        _ = c.handle(f(0, (1, 0.96, 0.4)))
        #expect(c.reset() == [])
    }
}
