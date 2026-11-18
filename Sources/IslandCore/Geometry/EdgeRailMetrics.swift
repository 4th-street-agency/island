import CoreGraphics
import Foundation

/// The tools on the right-edge rail, top to bottom (rail rings design, 2026-11-13). The three ring tools lead, Now Playing,
/// Calendar and Breaks, since they show progress rings; the rest keep their Edge Rail order (step 2, 2026-11-10). Settings
/// is last and always there, so a Mac with only the rail and no menu bar icon can still reach Settings (controller
/// ruling, final review 2026-11-10).
public enum EdgeRailTool: String, CaseIterable, Sendable {
    case media, calendar, breaks, timer, agents, tray, clipboard, capture, settings

    /// The tools that carry a progress ring on the slim rail (rail rings design, 2026-11-13).
    public static let ringTools: [EdgeRailTool] = [.media, .calendar, .breaks]

    public var symbol: String {
        switch self {
        case .media: "music.note"
        case .timer: "timer"
        case .breaks: IslandSymbols.screenBreak
        case .calendar: "calendar"
        case .agents: "sparkles"
        case .tray: "tray.full"
        case .clipboard: "doc.on.clipboard"
        case .capture: "camera.viewfinder"
        case .settings: "gearshape"
        }
    }

    public var title: String {
        switch self {
        case .media: "Now Playing"
        case .timer: "Timer"
        case .breaks: "Breaks"
        case .calendar: "Calendar"
        case .agents: "Agents"
        case .tray: "Tray"
        case .clipboard: "Clipboard"
        case .capture: "Capture"
        case .settings: "Settings"
        }
    }

    /// The panel tab this tool opens; Capture and Settings are not tabs.
    public var tab: PanelTab? {
        switch self {
        case .media: .media
        case .timer: .timer
        case .breaks: .breaks
        case .calendar: .calendar
        case .agents: .agents
        case .tray: .tray
        case .clipboard: .clipboard
        case .capture, .settings: nil
        }
    }

    /// The tools to draw: a tool whose feature is switched off in General, Features is left out; Settings always stays.
    public static func visible(hiddenTabs: Set<PanelTab>, captureEnabled: Bool) -> [EdgeRailTool] {
        allCases.filter { tool in
            if let tab = tool.tab { return !hiddenTabs.contains(tab) }
            return tool == .settings || captureEnabled
        }
    }

    /// The tools for the switches in General, Features that are on. The rail reads this from the preferences
    /// themselves rather than from the model's copy, which updates a turn later (final review 2026-11-10).
    public static func visible(enabled: Set<FeatureSwitch>) -> [EdgeRailTool] {
        visible(hiddenTabs: FeatureSwitch.hiddenTabs(enabled: enabled), captureEnabled: enabled.contains(.capture))
    }
}

/// One cubic Bezier segment, for the rail's shoulders.
public struct EdgeRailCurve: Equatable, Sendable {
    public var from, control1, control2, to: CGPoint

    public init(from: CGPoint, control1: CGPoint, control2: CGPoint, to: CGPoint) {
        self.from = from
        self.control1 = control1
        self.control2 = control2
        self.to = to
    }
}

/// Every frame of the edge rail, in points (rail rings design, 2026-11-13). Window local, top left origin; the window
/// is `width` wide and as tall as the visible frame, flush with the edge it lives on (Edge Rail spec, 2026-11-10).
///
/// The rail is 36 wide and flush with the screen edge: a top shoulder 54 along the edge, a body, and a bottom shoulder
/// 54 along the edge. At rest the body holds one 48 pt row per ring in use (24 with none); open, it grows downward from
/// the same top into a 1 pt divider and one 36 pt row per other tool, so the ring rows never move. The anchor fraction
/// places the vertical center of the rest rail in its full form, every visible ring tool drawn as a ring (settled
/// reading of the spec), and that top is clamped so the tallest open form ends 12 above the visible frame's bottom
/// and 12 below its top. Hidden rings therefore shorten the rail from the bottom.
///
/// On the left edge (rail drag, Isaac 2026-11-11) every frame is the right edge frame mirrored about the window's
/// vertical center line, x' = width - x - w: the rail hugs x = 0, the label and the card open to the right of it.
public struct EdgeRailMetrics: Equatable, Sendable {
    public static let width: CGFloat = 380
    public static let hoverDelay: TimeInterval = 0.15
    public static let closeDelay: TimeInterval = 0.3
    public static let cardWidth: CGFloat = 300
    public static let cardMaxHeight: CGFloat = 420

    public static let railWidth: CGFloat = 36
    /// How far each shoulder runs along the screen edge.
    public static let shoulder: CGFloat = 54
    /// The top shoulder for the right edge, in a 36 by 54 box with the screen edge at x = 36: from the edge it scoops
    /// in to the rail's inner face, vertical at both ends so it meets the edge and the body without a corner.
    public static let topShoulder = EdgeRailCurve(from: CGPoint(x: 36, y: 0), control1: CGPoint(x: 36, y: 34.5),
                                                  control2: CGPoint(x: 0, y: 30), to: CGPoint(x: 0, y: 54))
    /// The bottom shoulder for the right edge, in the same box: from the inner face back out to the edge.
    public static let bottomShoulder = EdgeRailCurve(from: CGPoint(x: 0, y: 0), control1: CGPoint(x: 0, y: 24),
                                                     control2: CGPoint(x: 36, y: 19.5), to: CGPoint(x: 36, y: 54))
    public static let dividerColorHex = "#3A3A3C"

    /// Tab mode (rail tab mode design, 2026-11-17): with rings off the rail rests as a 5 by 72 tab. It is the same rail
    /// shape with a 46 body pushed 31 toward the screen edge so only its inner 5 show.
    public static let tabWidth: CGFloat = 5
    public static let tabBody: CGFloat = 46
    /// How far the tab's top sits below the rail's top: (154 - 72) / 2.
    public static let tabRise: CGFloat = 41
    public static let tabLength: CGFloat = 72
    /// The tab's hot zone: 6 wide at the edge, 120 along it, centered on the tab.
    public static let tabHotWidth: CGFloat = 6
    public static let tabHotLength: CGFloat = 120

    static let screenMargin: CGFloat = 12
    /// A ring row's pitch and its first row's inset: ring tops at 2, 50 and 98 in a 136 rest body. Public so the ring
    /// view reads the same values (final review of feat/rail-rings, 2026-11-16).
    public static let ringPitch: CGFloat = 48
    public static let ringInset: CGFloat = 2
    static let toolRow: CGFloat = 36
    /// The rest body with no rings in use.
    static let emptyBody: CGFloat = 24
    /// The divider sits 4 under the rest body and the tool rows start 10 under it.
    static let dividerGap: CGFloat = 4
    static let toolsGap: CGFloat = 10
    static let dividerWidth: CGFloat = 14
    static let labelGap: CGFloat = 10
    static let cardGap: CGFloat = 12
    static let cardLift: CGFloat = 8
    static let pointerSlop: CGFloat = 10

    /// The body at rest: 24 with no rings, else 48 a ring less the last row's 8 (136 with three).
    public static func restBody(rings: Int) -> CGFloat {
        rings <= 0 ? emptyBody : ringPitch * CGFloat(rings) - 8
    }

    /// The body open: with no rings one 36 pt row a tool (at least the empty 24); with rings the rest body, the
    /// divider's 10 and one 36 pt row per other tool (362 with three rings and nine tools).
    public static func openBody(rings: Int, tools: Int) -> CGFloat {
        guard rings > 0 else { return max(emptyBody, toolRow * CGFloat(max(0, tools))) }
        return restBody(rings: rings) + toolsGap + toolRow * CGFloat(max(0, tools - rings))
    }

    public var height: CGFloat
    public var layout: EdgeRailLayout
    /// Where the full rest rail's center sits as a fraction of the height (`island.edgeAnchors`); the middle until a
    /// drop lands. Stored as given: `top` clamps it, and `clampedAnchor` is the fraction that clamp lands on.
    public var anchor: CGFloat
    public var side: EdgeSide
    /// Rings off: the rail rests as a tab (`tabWidth` by `tabLength`) instead of the 36 pt ring rail. Only the rest
    /// frames change; `top` and every open frame are as they are untabbed.
    public var tabbed: Bool
    /// The rail opened away from its rest place (edge trigger): at rest it sits fully past the screen edge, so it is
    /// invisible and has no grab area or hot zone. Open frames are as they are when not away.
    public var away: Bool
    /// The resting tab is hidden because a push on a free edge opens the rail (`EdgeTrigger.concealsTab`, 2026-11-18):
    /// at rest it sits fully past the edge with no hot zone or grab area, as an away rail does. Open frames are as
    /// they are when shown.
    public var concealed: Bool

    public init(height: CGFloat, layout: EdgeRailLayout, anchor: CGFloat = 0.5, side: EdgeSide = .right,
                tabbed: Bool = false, away: Bool = false, concealed: Bool = false) {
        self.height = height
        self.layout = layout
        self.anchor = Self.finite(anchor)
        self.side = side
        self.tabbed = tabbed
        self.away = away
        self.concealed = concealed
    }

    /// Nothing shows at rest: the rail is away, or the tab is concealed.
    private var hiddenAtRest: Bool { away || concealed }

    /// How far the drawn rail shape is pushed toward the screen edge at rest: 36 less the 5 that show, 31 when tabbed,
    /// the full 36 when away or concealed.
    public var peek: CGFloat { hiddenAtRest ? Self.railWidth : tabbed ? Self.railWidth - Self.tabWidth : 0 }

    /// The drawn 36 wide rail's top left with no peek, as placed on `side`.
    public var shapeOrigin: CGPoint {
        placed(CGRect(x: Self.width - Self.railWidth, y: top, width: Self.railWidth, height: 0)).origin
    }

    /// A non-finite anchor is the middle: NaN or an infinity would put the rail nowhere, out of reach (stress test of
    /// main, 2026-11-11; a drag's pointer maths or a damaged stored value could make one).
    static func finite(_ anchor: CGFloat) -> CGFloat { anchor.isFinite ? anchor : 0.5 }

    /// The rest rail in its full form, every visible ring tool a ring: what the anchor centers.
    private var fullRestLength: CGFloat { 2 * Self.shoulder + Self.restBody(rings: layout.ringCapacity) }

    /// The tallest open rail this layout's tools can make: what the clamp leaves room for.
    private var tallestOpenLength: CGFloat {
        2 * Self.shoulder + Self.openBody(rings: layout.ringCapacity, tools: layout.tools.count)
    }

    /// Where the top shoulder starts: the full rest rail centered on the anchor, clamped 12 from the top and so the
    /// tallest open rail ends 12 above the bottom.
    public var top: CGFloat {
        let y = height * Self.finite(anchor) - fullRestLength / 2
        let lower = Self.screenMargin
        let upper = max(lower, height - Self.screenMargin - tallestOpenLength)
        return min(max(y, lower), upper)
    }

    public var bodyTop: CGFloat { top + Self.shoulder }
    public var restBodyHeight: CGFloat { tabbed ? Self.tabBody : Self.restBody(rings: layout.ringCount) }
    public var openBodyHeight: CGFloat { Self.openBody(rings: layout.ringCount, tools: layout.tools.count) }

    /// The rail at rest, shoulders included: 36 wide, flush with the edge.
    public var restRail: CGRect {
        guard tabbed else { return placed(railFrame(body: restBodyHeight)) }
        return placed(CGRect(x: Self.width - Self.tabWidth, y: top + Self.tabRise, width: Self.tabWidth,
                             height: Self.tabLength))
    }

    /// The rail open: the same top, grown downward.
    public var openRail: CGRect { placed(railFrame(body: openBodyHeight)) }

    /// What wakes the rail: the rest rail's bounding box, shoulders included (settled reading of the spec).
    public var hotZone: CGRect {
        guard !hiddenAtRest else { return .null }
        guard tabbed else { return restRail }
        return placed(CGRect(x: Self.width - Self.tabHotWidth, y: restRail.midY - Self.tabHotLength / 2,
                             width: Self.tabHotWidth, height: Self.tabHotLength))
    }

    /// Where a press may grab the rail. At rest the whole rest rail. Open, the top shoulder plus the rest body (only
    /// the shoulder with no rings), so the hold-to-drag press still lifts a rail a hover opened while the divider and
    /// the tool rows below, which the rest rail's bottom shoulder overlaps, keep their own buttons (settled reading of
    /// the spec; Review Focus 5).
    public func grabArea(open: Bool) -> CGRect {
        guard !hiddenAtRest else { return .null }
        guard open else { return tabbed ? hotZone : restRail }
        let length = Self.shoulder + (layout.ringCount > 0 ? restBodyHeight : 0)
        return placed(CGRect(x: Self.width - Self.railWidth, y: top, width: Self.railWidth, height: length))
    }

    /// 14 by 1, centered in the rail, 4 under the rest body. Nil without rings: there is nothing to divide.
    public var divider: CGRect? {
        guard layout.ringCount > 0 else { return nil }
        return placed(CGRect(x: Self.width - (Self.railWidth + Self.dividerWidth) / 2,
                             y: bodyTop + restBodyHeight + Self.dividerGap, width: Self.dividerWidth, height: 1))
    }

    /// A row, 36 by 36 at the rail's x: a ring row 48 apart from 2 into the body, a tool row 36 apart from 10 under
    /// the rest body (from the body's top with no rings).
    public func rowFrame(_ index: Int) -> CGRect {
        let y: CGFloat
        if index < layout.ringCount {
            y = bodyTop + Self.ringInset + Self.ringPitch * CGFloat(index)
        } else {
            let toolsTop = layout.ringCount > 0 ? restBodyHeight + Self.toolsGap : 0
            y = bodyTop + toolsTop + Self.toolRow * CGFloat(index - layout.ringCount)
        }
        return placed(CGRect(x: Self.width - Self.railWidth, y: y, width: Self.railWidth, height: Self.toolRow))
    }

    /// The row under a pointer on the open rail: the one whose center is nearest its height. The x range is the rail
    /// widened by 10 each side and y must be inside the open rail, edges included, so the shoulders and the divider
    /// gap count as the nearest row. Nil outside, or with no rows.
    public func toolIndex(at point: CGPoint) -> Int? {
        let r = openRail
        guard point.x >= r.minX - Self.pointerSlop, point.x <= r.maxX + Self.pointerSlop,
              point.y >= r.minY, point.y <= r.maxY else { return nil }
        return toolIndex(nearestY: point.y)
    }

    /// The row whose center is nearest a height, whatever the x (a tie goes to the row above): what a dwell or a click on
    /// the rest rail selects. Nil with no rows.
    public func toolIndex(nearestY y: CGFloat) -> Int? {
        nearestRow(to: y, in: 0..<layout.tools.count)
    }

    /// The ring row under a press on the rest rail: inside the rail's width and the rest body, the nearest ring row.
    /// Nil over the shoulders, outside, or with no rings.
    public func restRingIndex(at point: CGPoint) -> Int? {
        guard !tabbed else { return nil }
        let r = restRail
        guard point.x >= r.minX, point.x <= r.maxX,
              point.y >= bodyTop, point.y <= bodyTop + restBodyHeight else { return nil }
        return nearestRow(to: point.y, in: 0..<layout.ringCount)
    }

    /// The label's anchor, y the row's center: on the right edge x is its trailing edge, 10 left of the rail; on the
    /// left edge x is its leading edge, 10 right of the rail.
    public func labelCenter(for index: Int) -> CGPoint {
        let y = rowFrame(index).midY
        let r = openRail
        return side == .left ? CGPoint(x: r.maxX + Self.labelGap, y: y) : CGPoint(x: r.minX - Self.labelGap, y: y)
    }

    /// The card beside a row: 12 into the screen from the rail, top 8 above the row, clamped 12 inside the visible
    /// frame and shortened when taller than the room (at most 420).
    public func card(for index: Int, height cardHeight: CGFloat) -> CGRect {
        let room = max(0, height - 2 * Self.screenMargin)
        let h = min(cardHeight, Self.cardMaxHeight, room)
        let y = clampedY(rowFrame(index).minY - Self.cardLift, length: h)
        let x = Self.width - Self.railWidth - Self.cardGap - Self.cardWidth
        return placed(CGRect(x: x, y: y, width: Self.cardWidth, height: h))
    }

    /// The anchor fraction that puts the rail's top at `top`, the inverse of `top` before the clamp: a drop keeps the
    /// rail's top where the floating copy's top was. The middle when the height is not positive or anything is not
    /// finite.
    public func anchor(forTop top: CGFloat) -> CGFloat {
        guard height > 0, height.isFinite, top.isFinite else { return 0.5 }
        let anchor = (top + fullRestLength / 2) / height
        return anchor.isFinite ? anchor : 0.5
    }

    /// The anchor fraction that puts the rest rail's top at `y`: the tab's top sits `tabRise` under the rail's top, so
    /// this is `anchor(forTop:)` of that top; the same as `anchor(forTop:)` when not tabbed.
    public func anchor(forRestTop y: CGFloat) -> CGFloat {
        anchor(forTop: tabbed ? y - Self.tabRise : y)
    }

    /// The anchor whose unclamped `top` puts the first row's center at `y` (window local, y down): `anchor(forTop:)` of
    /// `y` less the first row's offset from `top`, which does not depend on the clamp. `top` then clamps as always.
    public func anchor(forFirstRowAt y: CGFloat) -> CGFloat {
        anchor(forTop: y - (rowFrame(0).midY - top))
    }

    /// The anchor as the clamp lands it: what a drop stores, so a stored anchor below the limit reads as the limit
    /// (Review Focus 4).
    public var clampedAnchor: CGFloat { anchor(forTop: top) }

    /// The same side with the top within half a point: a drop that lands here changes nothing, so nothing is written
    /// (review of feat/rail-drag, 2026-11-11).
    public func isSamePlace(as other: EdgeRailMetrics) -> Bool {
        side == other.side && abs(top - other.top) < 0.5
    }

    /// The right edge rail with a body of `body`.
    private func railFrame(body: CGFloat) -> CGRect {
        CGRect(x: Self.width - Self.railWidth, y: top, width: Self.railWidth, height: 2 * Self.shoulder + body)
    }

    /// The index in `rows` whose row center is nearest `y`, the lower index on a tie. Nil when `rows` is empty.
    private func nearestRow(to y: CGFloat, in rows: Range<Int>) -> Int? {
        // `min(by:)` keeps the first of equal elements, so a tie goes to the lower index.
        rows.min { abs(rowFrame($0).midY - y) < abs(rowFrame($1).midY - y) }
    }

    /// A right edge frame as it sits on this metrics' side.
    private func placed(_ rect: CGRect) -> CGRect {
        guard side == .left else { return rect }
        return CGRect(x: Self.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }

    private func clampedY(_ y: CGFloat, length: CGFloat) -> CGFloat {
        let lower = Self.screenMargin
        let upper = max(lower, height - Self.screenMargin - length)
        return min(max(y, lower), upper)
    }
}
