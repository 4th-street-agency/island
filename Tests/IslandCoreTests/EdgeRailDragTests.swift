import CoreGraphics
import Testing
@testable import IslandCore

/// Rail drag (Isaac 2026-11-11): where a dropped tab lands, and when a press on the tab is a click, a lift or neither.
@Suite struct EdgeDropTests {
    // The MacBook's screen: 1728 wide, so its midline is 864.
    @Test func theNearerSideWins() {
        #expect(EdgeDrop.side(pointerX: 100, screenMinX: 0, screenMaxX: 1728) == .left)
        #expect(EdgeDrop.side(pointerX: 1700, screenMinX: 0, screenMaxX: 1728) == .right)
        #expect(EdgeDrop.side(pointerX: 863.9, screenMinX: 0, screenMaxX: 1728) == .left)
        // Exactly on the midline stays on the right, where the rail starts.
        #expect(EdgeDrop.side(pointerX: 864, screenMinX: 0, screenMaxX: 1728) == .right)
        // Both ends, and a pointer that wandered off the screen.
        #expect(EdgeDrop.side(pointerX: 0, screenMinX: 0, screenMaxX: 1728) == .left)
        #expect(EdgeDrop.side(pointerX: 1728, screenMinX: 0, screenMaxX: 1728) == .right)
        #expect(EdgeDrop.side(pointerX: -50, screenMinX: 0, screenMaxX: 1728) == .left)
        #expect(EdgeDrop.side(pointerX: 2400, screenMinX: 0, screenMaxX: 1728) == .right)
        // A screen that does not start at 0 (the Studio Display to the MacBook's right).
        #expect(EdgeDrop.side(pointerX: 2900, screenMinX: 1728, screenMaxX: 4288) == .left)
        #expect(EdgeDrop.side(pointerX: 3100, screenMinX: 1728, screenMaxX: 4288) == .right)
    }

    @Test func theAnchorIsThePointersHeightClampedAsTheMetricsClampIt() {
        // Visible frame 1088 tall starting 38 below the top of the screen (top left origin).
        #expect(EdgeDrop.anchor(pointerY: 38 + 544, visibleMinY: 38, visibleHeight: 1088) == 0.5)
        #expect(EdgeDrop.anchor(pointerY: 38 + 272, visibleMinY: 38, visibleHeight: 1088) == 0.25)
        // Both ends are kept 40 clear, as `EdgeRailMetrics.anchorY` keeps the handle.
        #expect(EdgeDrop.anchor(pointerY: 38, visibleMinY: 38, visibleHeight: 1088) == 40.0 / 1088)
        #expect(EdgeDrop.anchor(pointerY: 0, visibleMinY: 38, visibleHeight: 1088) == 40.0 / 1088)
        #expect(EdgeDrop.anchor(pointerY: 38 + 1088, visibleMinY: 38, visibleHeight: 1088) == 1048.0 / 1088)
        #expect(EdgeDrop.anchor(pointerY: 5000, visibleMinY: 38, visibleHeight: 1088) == 1048.0 / 1088)
        // No height: the middle.
        #expect(EdgeDrop.anchor(pointerY: 100, visibleMinY: 0, visibleHeight: 0) == 0.5)
    }

    /// A pointer or frame that is not a number drops at the middle (stress test of main, 2026-11-11).
    @Test func aNonFiniteDropIsTheMiddle() {
        for bad in [CGFloat.nan, .infinity, -.infinity] {
            #expect(EdgeDrop.anchor(pointerY: bad, visibleMinY: 38, visibleHeight: 1088) == 0.5)
            #expect(EdgeDrop.anchor(pointerY: 600, visibleMinY: bad, visibleHeight: 1088) == 0.5)
            #expect(EdgeDrop.anchor(pointerY: 600, visibleMinY: 38, visibleHeight: bad) == 0.5)
        }
        // A side is still chosen: the right, where the rail starts.
        #expect(EdgeDrop.side(pointerX: .nan, screenMinX: 0, screenMaxX: 1728) == .right)
    }

    @Test func theDroppedAnchorPutsTheHandleUnderThePointer() {
        for y: CGFloat in [10, 38, 200, 600, 1000, 1126, 2000] {
            let anchor = EdgeDrop.anchor(pointerY: y, visibleMinY: 38, visibleHeight: 1088)
            let handleY = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: anchor).anchorY
            #expect(abs(handleY - min(max(y - 38, 40), 1048)) < 1e-9, "\(y)")
        }
    }
}

@Suite struct EdgeTabPressTests {
    private let origin = CGPoint(x: 100, y: 500)

    @Test func aQuickStillPressIsAClick() {
        var press = EdgeTabPress(at: origin, time: 10)
        press.moved(to: CGPoint(x: 102, y: 502), time: 10.1)
        #expect(press.phase == .pressing)
        #expect(press.released(at: CGPoint(x: 102, y: 502), time: 10.2) == .click)
    }

    @Test func holdingAQuarterSecondLifts() {
        var press = EdgeTabPress(at: origin, time: 10)
        press.held(time: 10.24)
        #expect(press.phase == .pressing)
        press.held(time: 10.25)
        #expect(press.phase == .lifted)
        // Once lifted the tab goes wherever the pointer goes.
        press.moved(to: CGPoint(x: 900, y: 40), time: 10.4)
        #expect(press.phase == .lifted)
        #expect(press.released(at: CGPoint(x: 900, y: 40), time: 11) == .drop)
    }

    @Test func movingUnderFourPointsBeforeTheLiftStillLifts() {
        var press = EdgeTabPress(at: origin, time: 0)
        press.moved(to: CGPoint(x: 103, y: 500), time: 0.1)
        press.held(time: 0.3)
        #expect(press.phase == .lifted)
    }

    @Test func movingFourPointsBeforeTheLiftIsNeither() {
        var press = EdgeTabPress(at: origin, time: 0)
        press.moved(to: CGPoint(x: 104.5, y: 500), time: 0.1)
        #expect(press.phase == .ignored)
        press.held(time: 0.5)
        #expect(press.phase == .ignored)
        #expect(press.released(at: origin, time: 0.6) == .none)

        var back = EdgeTabPress(at: origin, time: 0)
        back.moved(to: CGPoint(x: 100, y: 496), time: 0.05)
        #expect(back.phase == .ignored)
        #expect(back.released(at: origin, time: 0.1) == .none)
    }

    @Test func releasingFourPointsAwayIsNotAClick() {
        var press = EdgeTabPress(at: origin, time: 0)
        #expect(press.released(at: CGPoint(x: 103.9, y: 500), time: 0.2) == .click)
        var far = EdgeTabPress(at: origin, time: 0)
        #expect(far.released(at: CGPoint(x: 104, y: 500), time: 0.2) == .none)
    }

    /// A late timer cannot turn a long hold into a click: the press lifted at 0.25 s whether or not a tick said so.
    @Test func aLongHoldIsALiftEvenWithoutATick() {
        var press = EdgeTabPress(at: origin, time: 0)
        press.moved(to: CGPoint(x: 140, y: 500), time: 0.3)
        #expect(press.phase == .lifted)
        var still = EdgeTabPress(at: origin, time: 0)
        #expect(still.released(at: origin, time: 0.4) == .drop)
    }

    @Test func escapePutsTheTabBack() {
        var press = EdgeTabPress(at: origin, time: 0)
        press.held(time: 0.3)
        press.cancel()
        #expect(press.phase == .ignored)
        #expect(press.released(at: CGPoint(x: 900, y: 40), time: 1) == .none)
    }

    @Test func theRuleUsesTheBriefsNumbers() {
        #expect(EdgeTabPress.liftDelay == 0.25)
        #expect(EdgeTabPress.clickSlop == 4)
        #expect(EdgeTabPress.liftScale == 1.15)
    }
}
