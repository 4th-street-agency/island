import CoreGraphics
import Testing
@testable import IslandCore

@Suite struct EdgeRailMetricsTests {
    /// Every tool with every ring in use: the rail's tallest form (rail rings design, 2026-11-13).
    private static let full = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))
    /// The MacBook's visible frame.
    private static let macBook: CGFloat = 1088

    private static func metrics(_ layout: EdgeRailLayout = full, anchor: CGFloat = 0.5,
                                side: EdgeSide = .right) -> EdgeRailMetrics {
        EdgeRailMetrics(height: macBook, layout: layout, anchor: anchor, side: side)
    }

    /// The layouts the frame tests walk: none, one, two and three rings in use, and Calendar switched off.
    private static let layouts: [EdgeRailLayout] = [
        EdgeRailLayout(visible: EdgeRailTool.allCases, rings: []),
        EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [.breaks]),
        EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [.media, .calendar]),
        full,
        EdgeRailLayout(visible: EdgeRailTool.allCases.filter { $0 != .calendar }, rings: Set(EdgeRailTool.ringTools)),
    ]

    // MARK: Rows

    @Test func layoutPutsRingsFirst() {
        #expect(Self.full.tools == EdgeRailTool.allCases)
        #expect(Self.full.ringCount == 3)
        #expect(Self.full.ringCapacity == 3)
        #expect(Self.full.ringTools == EdgeRailTool.ringTools)

        // A hidden ring's tool heads the rows below the divider, before Timer.
        let breaks = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [.breaks])
        #expect(breaks.tools == [.breaks, .media, .calendar, .timer, .agents, .tray, .clipboard, .capture, .settings])
        #expect(breaks.ringCount == 1)
        #expect(breaks.ringCapacity == 3)
        #expect(breaks.ringTools == [.breaks])

        let noCalendar = EdgeRailLayout(visible: EdgeRailTool.allCases.filter { $0 != .calendar },
                                        rings: Set(EdgeRailTool.ringTools))
        #expect(noCalendar.ringTools == [.media, .breaks])
        #expect(noCalendar.ringCapacity == 2)

        let settings = EdgeRailLayout(visible: [.settings], rings: Set(EdgeRailTool.ringTools))
        #expect(settings.ringCapacity == 0)
        #expect(settings.ringCount == 0)
        #expect(settings.tools == [.settings])
    }

    @Test func bodiesMatchThePrototype() {
        #expect([0, 1, 2, 3].map { EdgeRailMetrics.restBody(rings: $0) } == [24, 40, 88, 136])
        #expect(EdgeRailMetrics.openBody(rings: 3, tools: 9) == 362)
        #expect(EdgeRailMetrics.openBody(rings: 0, tools: 9) == 324)
        #expect(EdgeRailMetrics.openBody(rings: 0, tools: 1) == 36)
    }

    // MARK: Frames

    @Test func partsSitWhereTheSpecPutsThem() {
        let m = Self.metrics()
        #expect(EdgeRailMetrics.railWidth == 36)
        #expect(EdgeRailMetrics.shoulder == 54)
        #expect(EdgeRailMetrics.dividerColorHex == "#3A3A3C")
        #expect(m.top == 422)
        #expect(m.bodyTop == 476)
        #expect(m.restBodyHeight == 136)
        #expect(m.openBodyHeight == 362)
        #expect(m.restRail == CGRect(x: 344, y: 422, width: 36, height: 244))
        #expect(m.openRail == CGRect(x: 344, y: 422, width: 36, height: 470))
        #expect(m.rowFrame(0) == CGRect(x: 344, y: 478, width: 36, height: 36))
        #expect(m.rowFrame(2).minY == 574)
        #expect(m.divider == CGRect(x: 355, y: 616, width: 14, height: 1))
        #expect(m.rowFrame(3).minY == 622)
        #expect(m.rowFrame(8).maxY == 838)
        #expect(m.labelCenter(for: 0) == CGPoint(x: 334, y: 496))
        #expect(m.card(for: 0, height: 380) == CGRect(x: 32, y: 470, width: 300, height: 380))
        #expect(m.hotZone == m.restRail)
    }

    @Test func studioDisplayCentersOnItsOwnHeight() {
        #expect(EdgeRailMetrics(height: 1410, layout: Self.full).top == 583)
    }

    /// The card is shortened to the room and kept 12 inside a screen too short for it.
    @Test func railAndCardStayInsideAShortScreen() {
        let m = EdgeRailMetrics(height: 440, layout: Self.full, anchor: 0.95)
        #expect(m.top == 12)
        #expect(m.card(for: 8, height: 420) == CGRect(x: 32, y: 12, width: 300, height: 416))
    }

    @Test func shouldersAreOneSmoothS() {
        let top = EdgeRailMetrics.topShoulder
        let bottom = EdgeRailMetrics.bottomShoulder
        #expect(top == EdgeRailCurve(from: CGPoint(x: 36, y: 0), control1: CGPoint(x: 36, y: 34.5),
                                     control2: CGPoint(x: 0, y: 30), to: CGPoint(x: 0, y: 54)))
        #expect(bottom == EdgeRailCurve(from: CGPoint(x: 0, y: 0), control1: CGPoint(x: 0, y: 24),
                                        control2: CGPoint(x: 36, y: 19.5), to: CGPoint(x: 36, y: 54)))
        for curve in [top, bottom] {
            // Vertical tangents at both ends: no corner where a shoulder meets the edge or the body.
            #expect(curve.from.x == curve.control1.x)
            #expect(curve.control2.x == curve.to.x)
            for point in [curve.from, curve.control1, curve.control2, curve.to] {
                #expect((0...36).contains(point.x) && (0...54).contains(point.y), "\(point)")
            }
        }
        // The scoop off the screen edge is the long handle, the corner into the body the short one.
        #expect(top.control1.y - top.from.y == 34.5)
        #expect(top.to.y - top.control2.y == 24)
        #expect(top.control1.y - top.from.y > top.to.y - top.control2.y)
        for layout in Self.layouts {
            #expect(Self.metrics(layout).restRail.width == 36)
        }
    }

    /// Review Focus 4: the rest position is clamped by the layout's own tallest form, so the open rail always ends
    /// 12 above the visible frame's bottom.
    @Test func theRestPositionLeavesRoomToOpen() {
        let low = Self.metrics(anchor: 0.95)
        #expect(low.top == 606)
        #expect(low.openRail.maxY == 1076)
        #expect(low.clampedAnchor == 728.0 / 1088)
        #expect(Self.metrics(anchor: 0).top == 12)
        // Fewer rings in use, same capacity: the top does not move.
        let fewer = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [.breaks])
        #expect(Self.metrics(fewer).top == 422)
        #expect(Self.metrics(fewer, anchor: 0.95).top == 606)
        // Calendar switched off: a shorter tallest form (196 at rest, 422 open) is clamped by its own length.
        let noCalendar = EdgeRailLayout(visible: EdgeRailTool.allCases.filter { $0 != .calendar },
                                        rings: Set(EdgeRailTool.ringTools))
        let shorter = Self.metrics(noCalendar, anchor: 0.95)
        #expect(shorter.top == 654)
        #expect(shorter.openRail.maxY == 1076)
        for layout in Self.layouts {
            #expect(Self.metrics(layout, anchor: 0.95).openRail.maxY <= 1076)
            #expect(Self.metrics(layout, anchor: 0).top == 12)
        }
    }

    /// The anchor places the full form's center, so hidden rings shorten the rest rail from the bottom.
    @Test func hiddenRingsShortenTheRestRailFromTheBottom() {
        let none = Self.metrics(EdgeRailLayout(visible: EdgeRailTool.allCases, rings: []))
        #expect(none.top == 422)
        #expect(none.restRail.height == 132)
        #expect(none.divider == nil)
        #expect(none.rowFrame(0).minY == 476)
        #expect(none.openRail.height == 432)

        let calendar = Self.metrics(EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [.calendar]))
        #expect(calendar.top == 422)
        #expect(calendar.restRail.height == 148)
        #expect(calendar.rowFrame(1).minY == 526)
    }

    // MARK: Pointer

    @Test func toolUnderThePointer() {
        let m = Self.metrics()
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 496)) == 0)
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 640)) == 3)
        // Over the divider gap, the nearer row.
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 618)) == 3)
        // Over the top shoulder, the first row.
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 430)) == 0)
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 421)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 892)) == 8)
        #expect(m.toolIndex(at: CGPoint(x: 360, y: 893)) == nil)
        #expect(m.toolIndex(at: CGPoint(x: 334, y: 496)) == 0)
        #expect(m.toolIndex(at: CGPoint(x: 333, y: 496)) == nil)
        #expect(m.toolIndex(nearestY: 10) == 0)
        #expect(m.toolIndex(nearestY: 2000) == 8)
        let empty = Self.metrics(EdgeRailLayout(visible: [], rings: []))
        #expect(empty.toolIndex(at: CGPoint(x: 360, y: 496)) == nil)
        #expect(empty.toolIndex(nearestY: 496) == nil)
    }

    @Test func aClickOnTheRestRailFindsItsRing() {
        let m = Self.metrics()
        #expect(m.restRingIndex(at: CGPoint(x: 360, y: 496)) == 0)
        #expect(m.restRingIndex(at: CGPoint(x: 360, y: 600)) == 2)
        // The top shoulder, below the rest body, and beside the rail.
        #expect(m.restRingIndex(at: CGPoint(x: 360, y: 440)) == nil)
        #expect(m.restRingIndex(at: CGPoint(x: 360, y: 640)) == nil)
        #expect(m.restRingIndex(at: CGPoint(x: 340, y: 496)) == nil)
        let none = Self.metrics(EdgeRailLayout(visible: EdgeRailTool.allCases, rings: []))
        for y in stride(from: CGFloat(400), through: 700, by: 4) {
            #expect(none.restRingIndex(at: CGPoint(x: 360, y: y)) == nil)
        }
    }

    /// Review Focus 5: the rest rail's bottom shoulder overlaps the divider and the first tool rows once open, so the
    /// open grab area stops at the rest body.
    @Test func theOpenGrabAreaNeverCoversAToolRow() {
        let m = Self.metrics()
        #expect(m.grabArea(open: false) == m.restRail)
        #expect(m.grabArea(open: true) == CGRect(x: 344, y: 422, width: 36, height: 190))
        for rings in [[], [EdgeRailTool.media], [.media, .calendar], EdgeRailTool.ringTools] {
            let layout = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(rings))
            #expect(layout.ringCount == rings.count)
            for side in EdgeSide.allCases {
                let m = Self.metrics(layout, side: side)
                for index in layout.ringCount..<layout.tools.count {
                    #expect(m.grabArea(open: true).maxY <= m.rowFrame(index).minY, "\(rings) \(index)")
                }
            }
        }
    }

    @Test func switchedOffFeaturesLeaveTheRail() {
        #expect(EdgeRailTool.visible(hiddenTabs: [.calendar, .clipboard], captureEnabled: false)
            == [.media, .breaks, .timer, .agents, .tray, .settings])
        #expect(EdgeRailTool.visible(hiddenTabs: [], captureEnabled: true).suffix(2) == [.capture, .settings])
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
        #expect(Array(EdgeRailTool.allCases.prefix(3)) == EdgeRailTool.ringTools)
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
    /// MacBook's 1088 tall visible frame, centered and high up, for every layout.
    @Test func everyFrameOnTheLeftMirrorsTheRight() {
        for layout in Self.layouts {
            for anchor: CGFloat in [0.5, 0.1] {
                let right = Self.metrics(layout, anchor: anchor)
                let left = Self.metrics(layout, anchor: anchor, side: .left)
                #expect(right.side == .right)
                #expect(left.top == right.top)
                #expect(left.restRail == Self.mirrored(right.restRail), "\(anchor)")
                #expect(left.openRail == Self.mirrored(right.openRail), "\(anchor)")
                #expect(left.hotZone == Self.mirrored(right.hotZone), "\(anchor)")
                for open in [false, true] {
                    #expect(left.grabArea(open: open) == Self.mirrored(right.grabArea(open: open)), "\(anchor) \(open)")
                }
                #expect(left.divider == right.divider.map(Self.mirrored), "\(anchor)")
                for index in layout.tools.indices {
                    #expect(left.rowFrame(index) == Self.mirrored(right.rowFrame(index)), "\(anchor) \(index)")
                    for height: CGFloat in [220, 380, 420] {
                        #expect(left.card(for: index, height: height) == Self.mirrored(right.card(for: index, height: height)))
                    }
                    let label = right.labelCenter(for: index)
                    #expect(left.labelCenter(for: index) == CGPoint(x: EdgeRailMetrics.width - label.x, y: label.y))
                }
            }
        }
    }

    /// Flush with the screen's left edge: the rail at x = 0, the label 10 and the card 12 right of it.
    @Test func theLeftEdgeHugsZero() {
        let m = Self.metrics(side: .left)
        #expect(m.restRail == CGRect(x: 0, y: 422, width: 36, height: 244))
        // The label's leading edge, 10 right of the rail.
        #expect(m.labelCenter(for: 0) == CGPoint(x: 46, y: 496))
        #expect(m.card(for: 0, height: 380) == CGRect(x: 48, y: 470, width: 300, height: 380))
    }

    /// A non-finite anchor (pointer maths, a damaged stored value) is the middle, so the rail never vanishes
    /// (stress test of main, 2026-11-11).
    @Test func aNonFiniteAnchorIsTheMiddle() {
        let middle = Self.metrics()
        for bad in [CGFloat.nan, .infinity, -.infinity] {
            for side in EdgeSide.allCases {
                let m = Self.metrics(anchor: bad, side: side)
                #expect(m.anchor == 0.5)
                #expect(m.top == 422)
                #expect(m.restRail == Self.metrics(side: side).restRail)
                #expect(m.clampedAnchor == 0.5)
            }
            var changed = middle
            changed.anchor = bad
            #expect(changed.top == 422)
            #expect(changed.openRail == middle.openRail)
        }
    }

    @Test func toolsAreFoundOnMirroredPoints() {
        for anchor: CGFloat in [0.5, 0.1] {
            let right = Self.metrics(anchor: anchor)
            let left = Self.metrics(anchor: anchor, side: .left)
            for x in stride(from: CGFloat(300), through: 380, by: 2) {
                for y in stride(from: right.openRail.minY - 4, through: right.openRail.maxY + 4, by: 7) {
                    let mirroredPoint = CGPoint(x: EdgeRailMetrics.width - x, y: y)
                    #expect(left.toolIndex(at: mirroredPoint) == right.toolIndex(at: CGPoint(x: x, y: y)), "\(x),\(y)")
                    #expect(left.restRingIndex(at: mirroredPoint) == right.restRingIndex(at: CGPoint(x: x, y: y)))
                    #expect(left.toolIndex(nearestY: y) == right.toolIndex(nearestY: y))
                }
            }
            #expect(left.toolIndex(at: CGPoint(x: 30, y: left.rowFrame(3).midY)) == 3)
            #expect(left.toolIndex(at: CGPoint(x: 350, y: left.rowFrame(3).midY)) == nil)
        }
    }

    @Test func timingsMatchTheSpec() {
        #expect(EdgeRailMetrics.width == 380)
        #expect(EdgeRailMetrics.hoverDelay == 0.15)
        #expect(EdgeRailMetrics.closeDelay == 0.3)
    }
}

@Suite("Edge rail tab mode") struct EdgeRailTabModeTests {
    private static let ringless = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [])

    private static func tabbed(anchor: CGFloat = 0.5, side: EdgeSide = .right) -> EdgeRailMetrics {
        EdgeRailMetrics(height: 900, layout: ringless, anchor: anchor, side: side, tabbed: true)
    }

    @Test func tabRestFrames() {
        let m = Self.tabbed()
        #expect(m.restRail == CGRect(x: 375, y: m.top + 41, width: 5, height: 72))
        #expect(m.restBodyHeight == 46)
        #expect(m.peek == 31)
        #expect(m.hotZone == CGRect(x: 374, y: m.restRail.midY - 60, width: 6, height: 120))
        #expect(m.grabArea(open: false) == m.hotZone)
    }

    @Test func tabLeftMirrors() {
        let left = Self.tabbed(side: .left)
        #expect(left.restRail == CGRect(x: 0, y: left.top + 41, width: 5, height: 72))
        #expect(left.hotZone == CGRect(x: 0, y: left.restRail.midY - 60, width: 6, height: 120))
        #expect(left.grabArea(open: false) == left.hotZone)
        #expect(left.shapeOrigin.x == 0)
        #expect(Self.tabbed().shapeOrigin.x == 344)
    }

    @Test func tabKeepsTopAndOpenRail() {
        let t = Self.tabbed()
        let u = EdgeRailMetrics(height: 900, layout: Self.ringless, anchor: 0.5)
        #expect(t.top == u.top)
        #expect(t.openRail == u.openRail)
        #expect(t.rowFrame(0) == u.rowFrame(0))
        #expect(t.openBodyHeight == u.openBodyHeight)
        #expect(u.peek == 0)
    }

    @Test func tabTopMatchesRingsForm() {
        let rings = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))
        for anchor in [0.1, 0.5, 0.95] as [CGFloat] {
            let t = Self.tabbed(anchor: anchor)
            let u = EdgeRailMetrics(height: 900, layout: rings, anchor: anchor)
            #expect(t.top == u.top)
        }
    }

    @Test func tabDropRoundTrip() {
        let m = Self.tabbed(anchor: 0.3)
        let back = EdgeRailMetrics(height: 900, layout: Self.ringless, anchor: m.anchor(forRestTop: m.restRail.minY),
                                   tabbed: true)
        #expect(abs(back.restRail.minY - m.restRail.minY) < 0.001)
        let u = EdgeRailMetrics(height: 900, layout: Self.ringless, anchor: 0.3)
        #expect(u.anchor(forRestTop: 200) == u.anchor(forTop: 200))
    }

    @Test func tabNoRingHit() {
        let m = Self.tabbed()
        #expect(m.restRingIndex(at: CGPoint(x: m.restRail.midX, y: m.restRail.midY)) == nil)
    }

    @Test func railRingsPrefIsGeneralControl() {
        #expect(SettingsPage.placement(of: .railRings) == .control(.general))
        #expect(PrefKey.railRings.rawValue == "rail.rings")
    }
}

@Suite("Edge rail away") struct EdgeRailAwayTests {
    private static let ringless = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [])
    private static let rings = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: Set(EdgeRailTool.ringTools))

    private static func away(_ layout: EdgeRailLayout, at y: CGFloat, side: EdgeSide = .right) -> EdgeRailMetrics {
        let base = EdgeRailMetrics(height: 1088, layout: layout, side: side, tabbed: layout.ringCount == 0)
        return EdgeRailMetrics(height: 1088, layout: layout, anchor: base.anchor(forFirstRowAt: y), side: side,
                               tabbed: layout.ringCount == 0, away: true)
    }

    @Test(arguments: [300, 500] as [CGFloat], [ringless, rings])
    func firstRowUnderPointer(y: CGFloat, layout: EdgeRailLayout) {
        #expect(abs(Self.away(layout, at: y).rowFrame(0).midY - y) < 0.001)
    }

    @Test(arguments: [ringless, rings])
    func firstRowClampsNearBottom(layout: EdgeRailLayout) {
        let low = Self.away(layout, at: 1080)
        #expect(low.openRail.maxY <= 1088 - 12)
        #expect(low.top >= 12)
        #expect(Self.away(layout, at: 5).top == 12)
    }

    @Test(arguments: [ringless, rings])
    func awayHidesAtRest(layout: EdgeRailLayout) {
        let m = Self.away(layout, at: 400)
        #expect(m.peek == 36)
        #expect(m.grabArea(open: false) == .null)
        #expect(m.grabArea(open: true) == .null)
        #expect(m.hotZone == .null)
        var home = m
        home.away = false
        #expect(m.openRail == home.openRail)
    }

    @Test func awayLeftMirrors() {
        let m = Self.away(Self.rings, at: 400, side: .left)
        #expect(m.shapeOrigin.x == 0)
        #expect(m.openRail.minX == 0)
    }

    @Test func awayParticipatesInEquality() {
        let a = EdgeRailMetrics(height: 900, layout: Self.rings)
        var b = a
        b.away = true
        #expect(a != b)
    }
}

/// Tab mode with a free edge to push (Isaac 2026-11-18: "the rail still shows, that should be hidden"): the tab rests
/// fully past the edge, with no hot zone and no grab area, and opens as it would anywhere else.
@Suite("Edge rail concealed tab") struct EdgeRailConcealedTests {
    private static let ringless = EdgeRailLayout(visible: EdgeRailTool.allCases, rings: [])

    @Test(arguments: [EdgeSide.left, .right])
    func concealedTabHidesAtRest(side: EdgeSide) {
        let shown = EdgeRailMetrics(height: 1088, layout: Self.ringless, side: side, tabbed: true)
        let hidden = EdgeRailMetrics(height: 1088, layout: Self.ringless, side: side, tabbed: true, concealed: true)
        #expect(hidden.peek == 36)
        #expect(hidden.hotZone == .null)
        #expect(hidden.grabArea(open: false) == .null)
        #expect(hidden.grabArea(open: true) == .null)
        #expect(hidden.openRail == shown.openRail)
        #expect(hidden.top == shown.top)
    }
}
