import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad recognizer") struct TrackpadRecognizerTests {
    private let allOn = TrackpadOptions(volume: true, brightness: true, tapPlayPause: true, tapMute: true,
                                        sensitivity: 1, edgeWidth: 0.08)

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

    @Test func deadZoneNeverEngages() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0, (1, 0.96, 0.05)))
        var y = 0.05
        while y < 0.5 {
            y += 0.05
            #expect(r.handle(f(y, (1, 0.96, y))) == [])
        }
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

    @Test func aSilentSlideReleasesAfterTheWatchdog() {
        var r = TrackpadGestureRecognizer(options: allOn)
        _ = r.handle(f(0.9, (1, 0.96, 0.40)))
        _ = r.handle(f(1.0, (1, 0.96, 0.44)))
        #expect(r.isSliding)
        #expect(r.tick(now: 1.2) == [])
        #expect(r.tick(now: 1.31) == [.release])
        #expect(!r.isSliding)
        #expect(r.tick(now: 2.0) == [])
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
