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
}
