import CoreGraphics
import Testing
@testable import IslandCore

@Suite struct EdgeRailMetricsTests {
    // A full rail has nine tools since Settings joined it (controller ruling, final review 2026-11-10).
    @Test func partsSitWhereTheSpecPutsThem() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 9)
        #expect(m.anchorY == 546.5)
        #expect(m.handle == CGRect(x: 375, y: 518.5, width: 5, height: 56))
        #expect(m.hotZone == CGRect(x: 374, y: 486.5, width: 6, height: 120))
        #expect(m.rail == CGRect(x: 328, y: 354.5, width: 44, height: 384))
        #expect(m.toolFrame(2) == CGRect(x: 328, y: 446.5, width: 44, height: 40))
        #expect(m.labelCenter(for: 2) == CGPoint(x: 318, y: 466.5))
        #expect(m.card(for: 2, height: 220) == CGRect(x: 16, y: 438.5, width: 300, height: 220))
    }

    @Test func handleFlaresExtendEightAlongTheEdgeInsideTheHotZone() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 9)
        #expect(EdgeRailMetrics.handleFlare == 8)
        #expect(m.handleBounds == CGRect(x: 375, y: 510.5, width: 5, height: 72))
        #expect(m.hotZone.contains(CGPoint(x: 377, y: m.handleBounds.minY)))
        #expect(m.handle == CGRect(x: 375, y: 518.5, width: 5, height: 56))
    }

    @Test func studioDisplayCentersOnItsOwnHeight() {
        let m = EdgeRailMetrics(height: 1410, toolCount: 9)
        #expect(m.anchorY == 705)
        #expect(m.rail == CGRect(x: 328, y: 513, width: 44, height: 384))
    }

    @Test func railAndCardStayInsideAShortScreen() {
        let m = EdgeRailMetrics(height: 440, toolCount: 9, anchor: 0.95)
        #expect(m.anchorY == 400)
        #expect(m.rail == CGRect(x: 328, y: 44, width: 44, height: 384))
        #expect(m.card(for: 8, height: 420) == CGRect(x: 16, y: 12, width: 300, height: 416))
    }

    @Test func toolUnderThePointer() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 9)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: 446.5 + 20)) == 2)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.minY + 2)) == 0)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.maxY - 2)) == 8)
        #expect(m.toolIndex(at: CGPoint(x: 200, y: 466.5)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 318, y: 466.5)) == 2)
        #expect(m.toolIndex(at: CGPoint(x: 317, y: 466.5)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.minY - 1)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.maxY + 1)) == nil)
    }

    /// Dwelling opens the rail on the row nearest the pointer's height, also from the hot zone beside the rail or past
    /// its ends (final review 2026-11-10).
    @Test func toolNearestThePointersHeight() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 9)
        #expect(m.toolIndex(nearestY: 446.5 + 20) == 2)
        #expect(m.toolIndex(nearestY: m.hotZone.midY) == m.toolIndex(at: CGPoint(x: 350, y: m.hotZone.midY)))
        #expect(m.toolIndex(nearestY: m.rail.minY - 30) == 0)
        #expect(m.toolIndex(nearestY: m.rail.maxY + 30) == 8)
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).toolIndex(nearestY: 546) == nil)
        // The handle sits within the rail's middle tool, so a dwell on it names that tool.
        #expect(m.toolIndex(nearestY: m.anchorY) == 4)
    }

    @Test func switchedOffFeaturesLeaveTheRail() {
        #expect(EdgeRailTool.visible(hiddenTabs: [.calendar, .clipboard], captureEnabled: false)
            == [.media, .timer, .breaks, .agents, .tray, .settings])
        #expect(EdgeRailTool.visible(hiddenTabs: [], captureEnabled: true).suffix(2) == [.capture, .settings])
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).rail.height == 24)
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).toolIndex(at: CGPoint(x: 350, y: 546)) == nil)
    }

    /// Read from the switches themselves, so a rail synced right after a defaults change is current (final review
    /// 2026-11-10): every switch on is all nine; Now Playing, Calendar and Capture off leave six, Settings always last.
    @Test func toolsFollowTheFeatureSwitches() {
        #expect(EdgeRailTool.visible(enabled: Set(FeatureSwitch.allCases)) == EdgeRailTool.allCases)
        let some = Set(FeatureSwitch.allCases).subtracting([.nowPlaying, .calendar, .capture])
        #expect(EdgeRailTool.visible(enabled: some) == [.timer, .breaks, .agents, .tray, .clipboard, .settings])
        #expect(EdgeRailTool.visible(enabled: []) == [.settings])
    }

    @Test func toolsCarryTheirSymbolTitleAndTab() {
        #expect(EdgeRailTool.allCases.map(\.title)
            == ["Now Playing", "Timer", "Breaks", "Calendar", "Agents", "Tray", "Clipboard", "Capture", "Settings"])
        #expect(EdgeRailTool.breaks.symbol == IslandSymbols.screenBreak)
        #expect(EdgeRailTool.capture.tab == nil)
        #expect(EdgeRailTool.settings.tab == nil)
        #expect(EdgeRailTool.settings.symbol == "gearshape")
        #expect(EdgeRailTool.media.tab == .media)
    }

    // MARK: The left edge (Isaac 2026-11-11)

    private static func mirrored(_ r: CGRect) -> CGRect {
        CGRect(x: EdgeRailMetrics.width - r.maxX, y: r.minY, width: r.width, height: r.height)
    }

    /// Every frame on the left is the right edge frame mirrored about the window's vertical center line, on the
    /// MacBook's 1088 tall visible frame with a full rail, centered and high up.
    @Test func everyFrameOnTheLeftMirrorsTheRight() {
        for anchor: CGFloat in [0.5, 0.1] {
            let right = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: anchor)
            let left = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: anchor, side: .left)
            #expect(right.side == .right)
            #expect(left.anchorY == right.anchorY)
            #expect(left.handle == Self.mirrored(right.handle), "\(anchor)")
            #expect(left.handleBounds == Self.mirrored(right.handleBounds), "\(anchor)")
            #expect(left.hotZone == Self.mirrored(right.hotZone), "\(anchor)")
            #expect(left.rail == Self.mirrored(right.rail), "\(anchor)")
            for index in 0..<9 {
                #expect(left.toolFrame(index) == Self.mirrored(right.toolFrame(index)), "\(anchor) \(index)")
                for height: CGFloat in [220, 380, 420] {
                    #expect(left.card(for: index, height: height) == Self.mirrored(right.card(for: index, height: height)))
                }
                let label = right.labelCenter(for: index)
                #expect(left.labelCenter(for: index) == CGPoint(x: EdgeRailMetrics.width - label.x, y: label.y))
            }
        }
    }

    /// Flush with the screen's left edge: the handle and hot zone at x = 0, the rail 8 in, the label 10 and the card
    /// 12 right of the rail.
    @Test func theLeftEdgeHugsZero() {
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, side: .left)
        #expect(m.handle == CGRect(x: 0, y: 516, width: 5, height: 56))
        #expect(m.handleBounds.minX == 0)
        #expect(m.hotZone == CGRect(x: 0, y: 484, width: 6, height: 120))
        #expect(m.rail == CGRect(x: 8, y: 352, width: 44, height: 384))
        // The label's leading edge, 10 right of the rail.
        #expect(m.labelCenter(for: 2) == CGPoint(x: 62, y: 464))
        #expect(m.card(for: 2, height: 220) == CGRect(x: 64, y: 436, width: 300, height: 220))
    }

    /// A non-finite anchor (pointer maths, a damaged stored value) is the middle, so the handle never vanishes
    /// (stress test of main, 2026-11-11).
    @Test func aNonFiniteAnchorIsTheMiddle() {
        let middle = EdgeRailMetrics(height: 1088, toolCount: 9)
        for bad in [CGFloat.nan, .infinity, -.infinity] {
            for side in EdgeSide.allCases {
                let m = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: bad, side: side)
                #expect(m.anchor == 0.5)
                #expect(m.anchorY == 544)
                #expect(m.handle == EdgeRailMetrics(height: 1088, toolCount: 9, side: side).handle)
                #expect(m.rail.minY.isFinite && m.hotZone.minY.isFinite)
            }
            var changed = middle
            changed.anchor = bad
            #expect(changed.anchorY == 544)
            #expect(changed.rail == middle.rail)
        }
    }

    @Test func toolsAreFoundOnMirroredPoints() {
        for anchor: CGFloat in [0.5, 0.1] {
            let right = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: anchor)
            let left = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: anchor, side: .left)
            for x in stride(from: CGFloat(300), through: 380, by: 2) {
                for y in stride(from: right.rail.minY - 4, through: right.rail.maxY + 4, by: 7) {
                    let mirroredPoint = CGPoint(x: EdgeRailMetrics.width - x, y: y)
                    #expect(left.toolIndex(at: mirroredPoint) == right.toolIndex(at: CGPoint(x: x, y: y)), "\(x),\(y)")
                    #expect(left.toolIndex(nearestY: y) == right.toolIndex(nearestY: y))
                }
            }
            #expect(left.toolIndex(at: CGPoint(x: 30, y: left.toolFrame(3).midY)) == 3)
            #expect(left.toolIndex(at: CGPoint(x: 350, y: left.toolFrame(3).midY)) == nil)
        }
    }

    @Test func timingsMatchTheSpec() {
        #expect(EdgeRailMetrics.width == 380)
        #expect(EdgeRailMetrics.hoverDelay == 0.15)
        #expect(EdgeRailMetrics.closeDelay == 0.3)
    }

    // Chip frames (Edge Rail step 3, 2026-11-11). The MacBook: height 1088, anchor 0.5, so anchorY 544, handle
    // y 516...572, handleBounds y 508...580.
    @Test func chipSizesMatchTheSpec() {
        #expect(EdgeRailMetrics.chipWidth == 40)
        #expect(EdgeRailMetrics.chipHeight == 40)
        #expect(EdgeRailMetrics.noticeChipHeight == 52)
        #expect(EdgeRailMetrics.chipGap == 6)
    }

    @Test func aNoticeStacksAboveAndTwoChipsBelowTheTab() {
        let m = EdgeRailMetrics(height: 1088, toolCount: 9)
        let f = m.chipFrames(above: [true], below: [false, false])
        // Above: 6 over 508 is 502, a 52 tall notice reaches up to 450. Below: 6 under 580 is 586, then 632.
        #expect(f.above == [CGRect(x: 330, y: 450, width: 40, height: 52)])
        #expect(f.below == [CGRect(x: 330, y: 586, width: 40, height: 40),
                            CGRect(x: 330, y: 632, width: 40, height: 40)])
    }

    @Test func mixedHeightsStackNearestFirst() {
        let m = EdgeRailMetrics(height: 1088, toolCount: 9)
        let f = m.chipFrames(above: [false, true], below: [true, false])
        #expect(f.above == [CGRect(x: 330, y: 462, width: 40, height: 40),
                            CGRect(x: 330, y: 404, width: 40, height: 52)])
        #expect(f.below == [CGRect(x: 330, y: 586, width: 40, height: 52),
                            CGRect(x: 330, y: 644, width: 40, height: 40)])
    }

    @Test func chipsOnTheLeftEdgeAreMirrored() {
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, side: .left)
        let f = m.chipFrames(above: [true], below: [false, false])
        #expect(f.above == [CGRect(x: 10, y: 450, width: 40, height: 52)])
        #expect(f.below == [CGRect(x: 10, y: 586, width: 40, height: 40),
                            CGRect(x: 10, y: 632, width: 40, height: 40)])
    }

    @Test func noChipsGiveNoFrames() {
        let f = EdgeRailMetrics(height: 1088, toolCount: 9).chipFrames(above: [], below: [])
        #expect(f.above.isEmpty)
        #expect(f.below.isEmpty)
    }

    @Test func anAboveStackNearTheTopIsCutToWhatFits() {
        // Anchor 0.25: anchorY 272, handleBounds minY 236. Four chips land at 190, 144, 98, 52. The fifth is the notice:
        // it would start at -6, inside the 12 pt margin, so it is left out and so is the chip after it.
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: 0.25)
        let f = m.chipFrames(above: [false, false, false, false, true, false], below: [])
        #expect(f.above.map(\.minY) == [190, 144, 98, 52])
        #expect(f.above.allSatisfy { $0.height == 40 && $0.minX == 330 })
    }

    @Test func aTabAtTheTopHasNoRoomAbove() {
        // At the 40 pt anchor clamp (anchor 0.05) no above chip can fit at height 1088.
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: 0.05)
        #expect(m.chipFrames(above: [false, false], below: []).above.isEmpty)
    }

    @Test func aNoticeInTheMiddleOfTheAboveStackStillFits() {
        // Anchor 0.25: three chips to y 98, then a notice at 40 (fits), then a chip would start at -6 and is left out.
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: 0.25)
        let f = m.chipFrames(above: [false, false, false, true, false], below: [])
        #expect(f.above.map(\.minY) == [190, 144, 98, 40])
    }

    @Test func aChipThatFitsAfterOneThatDoesNotIsStillDroppedAbove() {
        // Height 200, anchor 0.5: handleBounds minY 64, so 58 is left above. A notice (52) would start at 6, too high;
        // a plain chip (40) would start at 18 and fit, but it comes after the notice, so it goes too.
        let m = EdgeRailMetrics(height: 200, toolCount: 9)
        #expect(m.chipFrames(above: [true, false], below: []).above.isEmpty)
        #expect(m.chipFrames(above: [false, true], below: []).above == [CGRect(x: 330, y: 18, width: 40, height: 40)])
    }

    @Test func aChipThatFitsAfterOneThatDoesNotIsStillDroppedBelow() {
        // Height 200, anchor 0.5: handleBounds maxY 136, so the first chip starts at 142 with 46 left before 188. A
        // notice (52) would end at 194, too low; a plain chip would end at 182 and fit, but follows the notice.
        let m = EdgeRailMetrics(height: 200, toolCount: 9)
        #expect(m.chipFrames(above: [], below: [true, false]).below.isEmpty)
        #expect(m.chipFrames(above: [], below: [false, true]).below == [CGRect(x: 330, y: 142, width: 40, height: 40)])
    }

    @Test func aChipExactlyOnTheMarginStays() {
        // Height 188, anchor 0.5: handleBounds 58...130. The above chip lands at y 12 and the below chip ends at 176,
        // both exactly 12 inside the frame; a second chip each way does not fit.
        let m = EdgeRailMetrics(height: 188, toolCount: 9)
        let f = m.chipFrames(above: [false, false], below: [false, false])
        #expect(f.above == [CGRect(x: 330, y: 12, width: 40, height: 40)])
        #expect(f.below == [CGRect(x: 330, y: 136, width: 40, height: 40)])
    }

    @Test func aBelowStackNearTheBottomIsCutToWhatFits() {
        // Anchor 0.75: anchorY 816, handleBounds maxY 852. Chips land at 858, 904, 950, 996 (to 1036); the next would
        // end at 1082, past 1076 (12 inside 1088).
        let m = EdgeRailMetrics(height: 1088, toolCount: 9, anchor: 0.75)
        let f = m.chipFrames(above: [], below: [false, false, false, false, false, false])
        #expect(f.below.map(\.minY) == [858, 904, 950, 996])
    }
}
