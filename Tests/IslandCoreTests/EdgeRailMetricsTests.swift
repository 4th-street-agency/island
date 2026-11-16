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
            == [.media, .breaks, .timer, .agents, .tray, .settings])
        #expect(EdgeRailTool.visible(hiddenTabs: [], captureEnabled: true).suffix(2) == [.capture, .settings])
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).rail.height == 24)
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).toolIndex(at: CGPoint(x: 350, y: 546)) == nil)
    }

    /// Read from the switches themselves, so a rail synced right after a defaults change is current (final review
    /// 2026-11-10): every switch on is all nine; Now Playing, Calendar and Capture off leave six, Settings always last.
    @Test func toolsFollowTheFeatureSwitches() {
        #expect(EdgeRailTool.visible(enabled: Set(FeatureSwitch.allCases)) == EdgeRailTool.allCases)
        let some = Set(FeatureSwitch.allCases).subtracting([.nowPlaying, .calendar, .capture])
        #expect(EdgeRailTool.visible(enabled: some) == [.breaks, .timer, .agents, .tray, .clipboard, .settings])
        #expect(EdgeRailTool.visible(enabled: []) == [.settings])
    }

    @Test func toolsCarryTheirSymbolTitleAndTab() {
        #expect(EdgeRailTool.allCases.map(\.title)
            == ["Now Playing", "Calendar", "Breaks", "Timer", "Agents", "Tray", "Clipboard", "Capture", "Settings"])
        #expect(EdgeRailTool.ringTools == [.media, .calendar, .breaks])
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
}
