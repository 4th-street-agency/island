import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad OSD throttle") struct TrackpadOSDThrottleTests {
    private let step = TrackpadOSDThrottle.interval

    @Test func firstOfferShows() {
        var t = TrackpadOSDThrottle()
        #expect(t.offer(0.4, at: 5) == 0.4)
    }

    @Test func offerWithinTheIntervalIsHeld() {
        var t = TrackpadOSDThrottle()
        _ = t.offer(0.4, at: 5)
        #expect(t.offer(0.5, at: 5 + step / 2) == nil)
        #expect(t.offer(0.6, at: 5 + step) == 0.6)
    }

    @Test func latestPendingWins() {
        var t = TrackpadOSDThrottle()
        _ = t.offer(0.0, at: 0)
        #expect(t.offer(0.1, at: 0.005) == nil)
        #expect(t.offer(0.2, at: 0.010) == nil)
        #expect(t.offer(0.3, at: 0.015) == nil)
        #expect(t.due(at: step) == 0.3)
        #expect(t.due(at: step * 2) == nil)
    }

    @Test func dueIsNilBeforeTheInterval() {
        var t = TrackpadOSDThrottle()
        _ = t.offer(0.0, at: 0)
        _ = t.offer(0.7, at: 0.01)
        #expect(t.due(at: 0.02) == nil)
        #expect(t.due(at: step) == 0.7)
    }

    @Test func neverMoreThanThirtyPerSecond() {
        var t = TrackpadOSDThrottle()
        var shown = 0
        for ms in 0...1000 {
            let time = Double(ms) / 1000
            if t.offer(Double(ms) / 1000, at: time) != nil { shown += 1 }
            if t.due(at: time) != nil { shown += 1 }
        }
        #expect(shown <= 31)
        #expect(shown >= 29)
    }

    @Test func finishShowsThePendingLevel() {
        var t = TrackpadOSDThrottle()
        _ = t.offer(0.1, at: 0)
        _ = t.offer(0.9, at: 0.001)
        #expect(t.finish() == 0.9)
        #expect(t.finish() == nil)
        #expect(t.offer(0.2, at: 0.002) == 0.2)
    }

    @Test func finishWithNothingPendingIsNil() {
        var t = TrackpadOSDThrottle()
        #expect(t.finish() == nil)
        _ = t.offer(0.5, at: 0)
        #expect(t.finish() == nil)
    }

    @Test func nanLevelIsIgnored() {
        var t = TrackpadOSDThrottle()
        #expect(t.offer(.nan, at: 0) == nil)
        #expect(t.offer(.infinity, at: 0) == nil)
        #expect(t.finish() == nil)
        #expect(t.offer(0.3, at: 0) == 0.3)
    }

    @Test func nonFiniteTimeShowsNow() {
        var t = TrackpadOSDThrottle()
        _ = t.offer(0.1, at: 0)
        #expect(t.offer(0.2, at: .nan) == 0.2)
    }
}
