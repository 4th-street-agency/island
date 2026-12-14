import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad zones") struct TrackpadZonesTests {
    private func z(_ x: Double, _ y: Double, width: Double = 0.08) -> TrackpadLanding {
        TrackpadEdgeZones.landing(x: x, y: y, edgeWidth: width)
    }

    private func edge(_ e: TrackpadEdge?, corner c: TrackpadCorner? = nil) -> TrackpadLanding {
        TrackpadLanding(edge: e, corner: c)
    }

    @Test func rightEdgeBoundaries() {
        #expect(z(0.92, 0.5) == edge(.right))
        #expect(z(0.919, 0.5) == edge(nil))
        #expect(z(1.0, 0.12) == edge(.right))
        #expect(z(1.0, 0.88) == edge(.right))
    }

    @Test func leftEdgeBoundaries() {
        #expect(z(0.08, 0.5) == edge(.left))
        #expect(z(0.081, 0.5) == edge(nil))
    }

    @Test func edgeWidthScales() {
        #expect(z(0.86, 0.5, width: 0.15) == edge(.right))
        #expect(z(0.94, 0.5, width: 0.05) == edge(nil))
    }

    @Test func edgesRunTheFullHeight() {
        // No dead zone at either end (2026-12-13 live bug): real slides start at the very top or bottom.
        for y in [0.0, 0.05, 0.119, 0.881, 0.95, 1.0] {
            #expect(z(0.0, y).edge == .left, "left at y \(y)")
            #expect(z(1.0, y).edge == .right, "right at y \(y)")
        }
    }

    @Test func cornersOverlapTheEdgeBand() {
        #expect(z(0.0, 0.95) == edge(.left, corner: .topLeft))
        #expect(z(0.95, 0.95) == edge(.right, corner: .topRight))
        #expect(z(0.5, 0.95) == edge(nil))
        // Bottom corners are edge only.
        #expect(z(0.0, 0.05) == edge(.left))
        #expect(z(1.0, 0.05) == edge(.right))
    }

    @Test func cornerSquareOutsideTheBandIsCornerOnly() {
        #expect(z(0.10, 0.95) == edge(nil, corner: .topLeft))
        #expect(z(0.90, 0.95) == edge(nil, corner: .topRight))
    }

    @Test func cornerBoundaries() {
        #expect(z(0.12, 0.95) == edge(nil, corner: .topLeft))
        #expect(z(0.1201, 0.95) == edge(nil))
        #expect(z(0.88, 0.95) == edge(nil, corner: .topRight))
        #expect(z(0.8799, 0.95) == edge(nil))
        // The corner starts just above y = 0.88.
        #expect(z(0.0, 0.8801) == edge(.left, corner: .topLeft))
        #expect(z(1.0, 0.8801) == edge(.right, corner: .topRight))
        #expect(z(0.0, 0.88) == edge(.left))
        #expect(z(0.5, 0.8801) == edge(nil))
    }

    @Test func aWideEdgeRunsThroughTheCornerSquareAndPastIt() {
        #expect(z(0.13, 0.95, width: 0.15) == edge(.left))
        #expect(z(0.87, 0.95, width: 0.15) == edge(.right))
        #expect(z(0.13, 0.5, width: 0.15) == edge(.left))
        #expect(z(0.12, 0.95, width: 0.15) == edge(.left, corner: .topLeft))
    }

    @Test func notFiniteLandsNowhere() {
        #expect(z(.nan, 0.5) == edge(nil))
        #expect(z(0.0, .infinity) == edge(nil))
    }

    @Test func disabledZonesAreNil() {
        var o = TrackpadOptions.defaults
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.95, options: o) == edge(.right))
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.5, options: o) == edge(.right))
        o.volume = false
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.5, options: o) == edge(nil))
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.95, options: o) == edge(nil))
        o.tapMute = true
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.95, options: o) == edge(nil, corner: .topRight))
        o.volume = true
        #expect(TrackpadEdgeZones.landing(x: 0.95, y: 0.95, options: o) == edge(.right, corner: .topRight))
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
