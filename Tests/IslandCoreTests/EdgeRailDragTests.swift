import CoreGraphics
import Testing
@testable import IslandCore

/// Rail drag (Isaac 2026-11-11): where a dropped tab lands, and when a press on the tab is a click, a lift or neither.
@Suite struct EdgeDropTests {
    static let full = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))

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

    /// A pointer or frame that is not a number drops at the middle (stress test of main, 2026-11-11).
    @Test func aNonFiniteDropIsTheMiddle() {
        // A side is still chosen: the right, where the rail starts.
        #expect(EdgeDrop.side(pointerX: .nan, screenMinX: 0, screenMaxX: 1728) == .right)
        let m = EdgeRailMetrics(height: 1088, layout: Self.full)
        #expect(m.anchor(forTop: .nan) == 0.5)
        for bad in [CGFloat.infinity, -CGFloat.infinity] {
            #expect(m.anchor(forTop: bad) == 0.5)
        }
        for height in [CGFloat.nan, .infinity, 0, -10] {
            #expect(EdgeRailMetrics(height: height, layout: Self.full).anchor(forTop: 200) == 0.5)
        }
    }

    /// The drop keeps the rail's top where the floating copy's top was, clamped as the rest position is (rail rings
    /// design, 2026-11-13; Review Focus 4): a drop too low lands at the lowest top that leaves room to open.
    @Test func aDropKeepsTheRailTopWhereTheCopyWas() {
        let here = EdgeRailMetrics(height: 1088, layout: Self.full)
        for top: CGFloat in [12, 200, 422, 606] {
            let landed = EdgeRailMetrics(height: 1088, layout: Self.full, anchor: here.anchor(forTop: top))
            #expect(abs(landed.top - top) < 1e-9, "\(top)")
        }
        #expect(EdgeRailMetrics(height: 1088, layout: Self.full, anchor: here.anchor(forTop: 900)).top == 606)
        #expect(EdgeRailMetrics(height: 1088, layout: Self.full, anchor: here.anchor(forTop: -50)).top == 12)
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

    // MARK: Review of feat/rail-drag (2026-11-11)

    /// A release swallowed by the system (screen lock, Mission Control, a hot corner) ends the press once the button
    /// has read up for the grace, so the press can never outlive the button.
    @Test func aLostReleaseEndsThePressAfterTheGrace() {
        var press = EdgeTabPress(at: origin, time: 0)
        let lost = [press.button(isDown: true, time: 0.1), press.button(isDown: false, time: 0.2),
                    press.button(isDown: false, time: 0.34), press.button(isDown: false, time: 0.36)]
        #expect(lost == [false, false, false, true])
        #expect(EdgeTabPress.lostReleaseGrace == 0.15)
    }

    /// A release still on its way (the button reads up a moment before the mouse up arrives) is not lost: the grace
    /// starts over whenever the button reads down again.
    @Test func aButtonReadingDownAgainRestartsTheGrace() {
        var press = EdgeTabPress(at: origin, time: 0)
        let lost = [press.button(isDown: false, time: 0.1), press.button(isDown: true, time: 0.2),
                    press.button(isDown: false, time: 0.3), press.button(isDown: false, time: 0.44),
                    press.button(isDown: false, time: 0.46)]
        #expect(lost == [false, false, false, false, true])
    }

    /// The tab stays under the finger where it was grabbed: its center is the pointer less the grab offset.
    @Test func theTabKeepsTheGrabOffset() {
        let press = EdgeTabPress(at: CGPoint(x: 1730, y: 520), time: 0, tabCenter: CGPoint(x: 1733.5, y: 500))
        #expect(press.grabOffset == CGSize(width: -3.5, height: 20))
        #expect(press.tabCenter(for: CGPoint(x: 1730, y: 520)) == CGPoint(x: 1733.5, y: 500))
        #expect(press.tabCenter(for: CGPoint(x: 900, y: 300)) == CGPoint(x: 903.5, y: 280))
        // Without a tab center the pointer is the center.
        #expect(EdgeTabPress(at: origin, time: 0).tabCenter(for: CGPoint(x: 7, y: 9)) == CGPoint(x: 7, y: 9))
    }
}

@Suite struct EdgeRailPlacingTests {
    /// The floating tab is kept on its own screen by its shadow's reach, so nothing of it shows on the next display.
    @Test func aPointIsClampedInsideAFrameByAMargin() {
        let screen = CGRect(x: -1736, y: 307, width: 1736, height: 1133)
        let margin = CGSize(width: 11, height: 53)
        #expect(EdgeDrop.clamped(CGPoint(x: -800, y: 900), to: screen, margin: margin) == CGPoint(x: -800, y: 900))
        #expect(EdgeDrop.clamped(CGPoint(x: 400, y: 900), to: screen, margin: margin) == CGPoint(x: -11, y: 900))
        #expect(EdgeDrop.clamped(CGPoint(x: -3000, y: 0), to: screen, margin: margin) == CGPoint(x: -1725, y: 360))
        #expect(EdgeDrop.clamped(CGPoint(x: -800, y: 5000), to: screen, margin: margin) == CGPoint(x: -800, y: 1387))
        #expect(EdgeDrop.clamped(CGPoint(x: 400, y: 900), to: screen, margin: .zero) == CGPoint(x: 0, y: 900))
        // A frame smaller than the margins keeps its center.
        #expect(EdgeDrop.clamped(CGPoint(x: 50, y: 50), to: CGRect(x: 0, y: 0, width: 10, height: 10), margin: margin)
            == CGPoint(x: 5, y: 5))
    }

    /// A drop that lands where the rail already was changes nothing, so no preference is written: the same side with
    /// the top within half a point.
    @Test func aDropOntoTheSamePlaceIsTheSamePlace() {
        let full = EdgeDropTests.full
        let here = EdgeRailMetrics(height: 1088, layout: full, anchor: 0.5)
        #expect(here.top == 422)
        #expect(here.isSamePlace(as: EdgeRailMetrics(height: 1088, layout: full, anchor: here.anchor(forTop: 422.2))))
        #expect(!here.isSamePlace(as: EdgeRailMetrics(height: 1088, layout: full, anchor: here.anchor(forTop: 423))))
        #expect(!here.isSamePlace(as: EdgeRailMetrics(height: 1088, layout: full, anchor: 0.5, side: .left)))
        // Anchors that clamp to the same top are the same place.
        let top = EdgeRailMetrics(height: 1088, layout: full, anchor: 0)
        #expect(top.top == 12)
        #expect(top.isSamePlace(as: EdgeRailMetrics(height: 1088, layout: full, anchor: 0.01)))
    }

    /// After a drop the rail does not open by itself: a dwell may arm only once the pointer has left the hot zone.
    @Test func theDwellWaitsForThePointerToLeaveAfterADrop() {
        var gate = EdgeDwellGate()
        let before = gate.pointer(inHotZone: true)
        gate.hold()
        let after = [gate.pointer(inHotZone: true), gate.pointer(inHotZone: true), gate.pointer(inHotZone: false),
                     gate.pointer(inHotZone: true)]
        #expect(before)
        #expect(after == [false, false, false, true])
    }
}
