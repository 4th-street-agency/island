import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad zones") struct TrackpadZonesTests {
    private func z(_ x: Double, _ y: Double, width: Double = 0.08) -> TrackpadZone? {
        TrackpadEdgeZones.zone(x: x, y: y, edgeWidth: width)
    }

    @Test func rightEdgeBoundaries() {
        #expect(z(0.92, 0.5) == .edge(.right))
        #expect(z(0.919, 0.5) == nil)
        #expect(z(1.0, 0.12) == .edge(.right))
        #expect(z(1.0, 0.119) == nil)
        #expect(z(1.0, 0.88) == .edge(.right))
    }

    @Test func leftEdgeBoundaries() {
        #expect(z(0.08, 0.5) == .edge(.left))
        #expect(z(0.081, 0.5) == nil)
    }

    @Test func edgeWidthScales() {
        #expect(z(0.86, 0.5, width: 0.15) == .edge(.right))
        #expect(z(0.94, 0.5, width: 0.05) == nil)
    }

    @Test func cornersWinOverEdges() {
        #expect(z(0.0, 0.95) == .corner(.topLeft))
        #expect(z(0.95, 0.95) == .corner(.topRight))
        #expect(z(0.5, 0.95) == nil)
    }

    @Test func cornerBoundaries() {
        #expect(z(0.12, 0.95) == .corner(.topLeft))
        #expect(z(0.1201, 0.95) == nil)
        #expect(z(0.88, 0.95) == .corner(.topRight))
        #expect(z(0.8799, 0.95) == nil)
        // Just above the shared line y = 0.88 is the corner; the line itself is the edge.
        #expect(z(0.0, 0.8801) == .corner(.topLeft))
        #expect(z(1.0, 0.8801) == .corner(.topRight))
        #expect(z(0.0, 0.88) == .edge(.left))
        #expect(z(0.5, 0.8801) == nil)
    }

    @Test func aWideEdgeNeverReachesPastTheCorner() {
        // An edge wider than the corner: above the strip, only the corner square counts.
        #expect(z(0.13, 0.95, width: 0.15) == nil)
        #expect(z(0.87, 0.95, width: 0.15) == nil)
        #expect(z(0.13, 0.5, width: 0.15) == .edge(.left))
        #expect(z(0.12, 0.95, width: 0.15) == .corner(.topLeft))
    }

    @Test func bottomEndIsDead() {
        #expect(z(0.0, 0.05) == nil)
        #expect(z(1.0, 0.05) == nil)
    }

    @Test func disabledZonesAreNil() {
        var o = TrackpadOptions.defaults
        #expect(TrackpadEdgeZones.zone(x: 0.95, y: 0.95, options: o) == nil)
        #expect(TrackpadEdgeZones.zone(x: 0.95, y: 0.5, options: o) == .edge(.right))
        o.volume = false
        #expect(TrackpadEdgeZones.zone(x: 0.95, y: 0.5, options: o) == nil)
        o.tapMute = true
        #expect(TrackpadEdgeZones.zone(x: 0.95, y: 0.95, options: o) == .corner(.topRight))
    }

    @Test func levelFollowsTravel() {
        #expect(abs(TrackpadLevel.level(start: 0.5, travel: 0.25, sensitivity: 1) - 0.75) < 1e-9)
        #expect(TrackpadLevel.level(start: 0.5, travel: 0.25, sensitivity: 2.0) == 1.0)
        #expect(abs(TrackpadLevel.level(start: 0.5, travel: -0.3, sensitivity: 1) - 0.2) < 1e-9)
        #expect(TrackpadLevel.level(start: 0.1, travel: -0.5, sensitivity: 1) == 0)
    }

    @Test func applyStepThrottles() {
        #expect(!TrackpadLevel.shouldApply(previous: 0.5, next: 0.501))
        #expect(TrackpadLevel.shouldApply(previous: 0.5, next: 0.503))
        #expect(TrackpadLevel.shouldApply(previous: nil, next: 0.5))
        #expect(TrackpadLevel.shouldApply(previous: 0.999, next: 1.0))
        #expect(!TrackpadLevel.shouldApply(previous: 1.0, next: 1.0))
    }
}
