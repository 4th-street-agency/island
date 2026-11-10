import CoreGraphics
import Testing
@testable import IslandCore

@Suite struct EdgeRailMetricsTests {
    @Test func partsSitWhereTheSpecPutsThem() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 8)
        #expect(m.anchorY == 546.5)
        #expect(m.handle == CGRect(x: 375, y: 518.5, width: 5, height: 56))
        #expect(m.hotZone == CGRect(x: 374, y: 486.5, width: 6, height: 120))
        #expect(m.rail == CGRect(x: 328, y: 374.5, width: 44, height: 344))
        #expect(m.toolFrame(2) == CGRect(x: 328, y: 466.5, width: 44, height: 40))
        #expect(m.labelCenter(for: 2) == CGPoint(x: 318, y: 486.5))
        #expect(m.card(for: 2, height: 220) == CGRect(x: 16, y: 458.5, width: 300, height: 220))
    }

    @Test func handleFlaresExtendEightAlongTheEdgeInsideTheHotZone() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 8)
        #expect(EdgeRailMetrics.handleFlare == 8)
        #expect(m.handleBounds == CGRect(x: 375, y: 510.5, width: 5, height: 72))
        #expect(m.hotZone.contains(CGPoint(x: 377, y: m.handleBounds.minY)))
        #expect(m.handle == CGRect(x: 375, y: 518.5, width: 5, height: 56))
    }

    @Test func studioDisplayCentersOnItsOwnHeight() {
        let m = EdgeRailMetrics(height: 1410, toolCount: 8)
        #expect(m.anchorY == 705)
        #expect(m.rail == CGRect(x: 328, y: 533, width: 44, height: 344))
    }

    @Test func railAndCardStayInsideAShortScreen() {
        let m = EdgeRailMetrics(height: 400, toolCount: 8, anchor: 0.95)
        #expect(m.anchorY == 360)
        #expect(m.rail == CGRect(x: 328, y: 44, width: 44, height: 344))
        #expect(m.card(for: 7, height: 420) == CGRect(x: 16, y: 12, width: 300, height: 376))
    }

    @Test func toolUnderThePointer() {
        let m = EdgeRailMetrics(height: 1093, toolCount: 8)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: 466.5 + 20)) == 2)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.minY + 2)) == 0)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.maxY - 2)) == 7)
        #expect(m.toolIndex(at: CGPoint(x: 200, y: 486.5)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 318, y: 486.5)) == 2)
        #expect(m.toolIndex(at: CGPoint(x: 317, y: 486.5)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.minY - 1)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 350, y: m.rail.maxY + 1)) == nil)
    }

    @Test func switchedOffFeaturesLeaveTheRail() {
        #expect(EdgeRailTool.visible(hiddenTabs: [.calendar, .clipboard], captureEnabled: false)
            == [.media, .timer, .breaks, .agents, .tray])
        #expect(EdgeRailTool.visible(hiddenTabs: [], captureEnabled: true).last == .capture)
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).rail.height == 24)
        #expect(EdgeRailMetrics(height: 1093, toolCount: 0).toolIndex(at: CGPoint(x: 350, y: 546)) == nil)
    }

    @Test func toolsCarryTheirSymbolTitleAndTab() {
        #expect(EdgeRailTool.allCases.map(\.title)
            == ["Now Playing", "Timer", "Breaks", "Calendar", "Agents", "Tray", "Clipboard", "Capture"])
        #expect(EdgeRailTool.breaks.symbol == IslandSymbols.screenBreak)
        #expect(EdgeRailTool.capture.tab == nil)
        #expect(EdgeRailTool.media.tab == .media)
    }

    @Test func timingsMatchTheSpec() {
        #expect(EdgeRailMetrics.width == 380)
        #expect(EdgeRailMetrics.hoverDelay == 0.15)
        #expect(EdgeRailMetrics.closeDelay == 0.3)
    }
}
