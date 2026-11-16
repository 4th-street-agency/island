import Testing
@testable import IslandCore

@Suite struct IslandMotionTests {
    @Test func alcoveDemoSpringsAreCarriedOverExactly() {
        #expect(IslandMotion.grow == SpringSpec(stiffness: 150, damping: 20))
        #expect(IslandMotion.shrink == SpringSpec(stiffness: 150, damping: 16))
        #expect(IslandMotion.peekOpen == SpringSpec(stiffness: 250, damping: 21))
        #expect(IslandMotion.hoverIn == SpringSpec(stiffness: 250, damping: 14))
        #expect(IslandMotion.contentIn == SpringSpec(stiffness: 150, damping: 14))
    }

    @Test func dampingRatioMatchesTheFormula() {
        #expect(abs(IslandMotion.grow.dampingRatio - 0.8165) < 0.001)
        #expect(abs(IslandMotion.expand.dampingRatio - 0.7778) < 0.001)
    }

    @Test func everySpringOvershootsALittleAndSettlesFast() {
        let all = [IslandMotion.grow, IslandMotion.shrink, IslandMotion.peekOpen, IslandMotion.peekClose,
                   IslandMotion.expand, IslandMotion.collapse, IslandMotion.hoverIn, IslandMotion.hoverOut,
                   IslandMotion.pressRelease, IslandMotion.contentIn, IslandMotion.contentOut]
        for spring in all {
            #expect(spring.dampingRatio < 1)
            #expect(spring.settleTime < 0.9)
        }
    }

    @Test func shapeChangesPickTheRightSpring() {
        #expect(IslandMotion.spring(from: .idle, to: .compact) == IslandMotion.grow)
        #expect(IslandMotion.spring(from: .compact, to: .idle) == IslandMotion.shrink)
        #expect(IslandMotion.spring(from: .compact, to: .peek) == IslandMotion.peekOpen)
        #expect(IslandMotion.spring(from: .peek, to: .compact) == IslandMotion.peekClose)
        #expect(IslandMotion.spring(from: .peek, to: .expanded) == IslandMotion.expand)
        #expect(IslandMotion.spring(from: .expanded, to: .idle) == IslandMotion.collapse)
        #expect(IslandMotion.spring(from: .compact, to: .compactWide) == IslandMotion.grow)
        #expect(IslandMotion.spring(from: .idle, to: .dropZone) == IslandMotion.peekOpen)
        #expect(IslandMotion.spring(from: .dropZone, to: .idle) == IslandMotion.peekClose)
        #expect(IslandMotion.spring(from: .dropZone, to: .expanded) == IslandMotion.expand)
    }

    /// The rail's springs are the prototype's (edge-rail.html): zeta 0.72 omega 14 to open, zeta 0.98 omega 19 to close.
    @Test func railSpringsMatchThePrototype() {
        #expect(IslandMotion.railOpen == SpringSpec(stiffness: 196, damping: 20.16))
        #expect(IslandMotion.railClose == SpringSpec(stiffness: 361, damping: 37.24))
        let times = stride(from: 0.001, through: 2.0, by: 0.001).map { $0 }
        let openPeak = times.map { IslandMotion.railOpen.value(at: $0) }.max() ?? 0
        #expect(openPeak > 1.03 && openPeak < 1.045)                       // about 3% overshoot
        #expect((times.last { abs(IslandMotion.railOpen.value(at: $0) - 1) > 0.01 } ?? 0) <= 0.52)
        #expect((times.map { IslandMotion.railClose.value(at: $0) }.max() ?? 0) <= 1.001)   // no overshoot
        #expect((times.last { abs(IslandMotion.railClose.value(at: $0) - 1) > 0.01 } ?? 0) <= 0.38)
        #expect(IslandMotion.railOpen.value(at: EdgeRailMotion.dividerIn) >= 0.8)          // shape mostly there
        #expect(EdgeRailMotion.toolDelay(0) == 0.21)
        #expect(abs(EdgeRailMotion.toolDelay(5) - 0.36) < 1e-9)
        #expect(EdgeRailMotion.toolsOut == 0.12 && EdgeRailMotion.shrinkDelay == 0.12)
    }
}
