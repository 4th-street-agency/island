import CoreGraphics
import Foundation

/// The tools on the right-edge rail, top to bottom (Edge Rail step 2, 2026-11-10). Settings is last and always there, so
/// a Mac with only the rail and no menu bar icon can still reach Settings (controller ruling, final review 2026-11-10).
public enum EdgeRailTool: String, CaseIterable, Sendable {
    case media, timer, breaks, calendar, agents, tray, clipboard, capture, settings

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

/// Every frame of the edge rail, in points. Window local, top left origin; the window is `width` wide and as tall as
/// the visible frame, flush with the edge it lives on (Edge Rail spec, 2026-11-10). On the left edge (rail drag, Isaac
/// 2026-11-11) every frame is the right edge frame mirrored about the window's vertical center line,
/// x' = width - x - w: the handle and hot zone hug x = 0, the label and the card open to the right of the rail.
public struct EdgeRailMetrics: Equatable, Sendable {
    public static let width: CGFloat = 380
    public static let hoverDelay: TimeInterval = 0.15
    public static let closeDelay: TimeInterval = 0.3
    public static let cardWidth: CGFloat = 300
    public static let cardMaxHeight: CGFloat = 420

    static let handleSize = CGSize(width: 5, height: 56)
    /// How far the handle's ends slope out along the screen edge, above and below it (Isaac 2026-11-10).
    public static let handleFlare: CGFloat = 8
    static let hotZoneWidth: CGFloat = 6
    static let hotZoneReach: CGFloat = 32
    static let railWidth: CGFloat = 44
    static let toolHeight: CGFloat = 40
    static let railPadding: CGFloat = 12
    static let edgeInset: CGFloat = 8
    static let screenMargin: CGFloat = 12
    /// The handle's center stays this far from the visible frame's top and bottom; `EdgeDrop.anchor` clamps the same.
    static let anchorMargin: CGFloat = 40
    static let labelGap: CGFloat = 10
    static let cardGap: CGFloat = 12
    static let cardLift: CGFloat = 8
    static let pointerSlop: CGFloat = 10
    /// Chips on the edge above and below the tab (Edge Rail step 3, 2026-11-11): 40 wide and tall, a notice 52 tall, 6 apart.
    public static let chipWidth: CGFloat = 40
    public static let chipHeight: CGFloat = 40
    public static let noticeChipHeight: CGFloat = 52
    public static let chipGap: CGFloat = 6

    public var height: CGFloat
    public var toolCount: Int
    /// Where the handle sits as a fraction of the height (`island.edgeAnchors`); the middle until a drag lands.
    public var anchor: CGFloat
    public var side: EdgeSide

    public init(height: CGFloat, toolCount: Int, anchor: CGFloat = 0.5, side: EdgeSide = .right) {
        self.height = height
        self.toolCount = max(0, toolCount)
        self.anchor = Self.finite(anchor)
        self.side = side
    }

    /// A non-finite anchor is the middle: NaN or an infinity would put the handle and rail nowhere, out of reach
    /// (stress test of main, 2026-11-11; a drag's pointer maths or a damaged stored value could make one).
    static func finite(_ anchor: CGFloat) -> CGFloat { anchor.isFinite ? anchor : 0.5 }

    /// The handle's vertical center, kept 40 pt clear of the top and bottom.
    public var anchorY: CGFloat {
        let lower = Self.anchorMargin
        let upper = max(lower, height - Self.anchorMargin)
        return min(max(height * Self.finite(anchor), lower), upper)
    }

    public var handle: CGRect {
        placed(CGRect(x: Self.width - Self.handleSize.width, y: anchorY - Self.handleSize.height / 2,
                      width: Self.handleSize.width, height: Self.handleSize.height))
    }

    /// The handle plus its flares: the frame the sloped tab is drawn in, 8 taller above and below, same width. At rest
    /// this is also what takes the mouse, for a click or a drag (Isaac 2026-11-11).
    public var handleBounds: CGRect {
        handle.insetBy(dx: 0, dy: -Self.handleFlare)
    }

    /// The strip that wakes the rail: the handle's height plus 32 above and below.
    public var hotZone: CGRect {
        placed(CGRect(x: Self.width - Self.hotZoneWidth, y: anchorY - Self.handleSize.height / 2 - Self.hotZoneReach,
                      width: Self.hotZoneWidth, height: Self.handleSize.height + 2 * Self.hotZoneReach))
    }

    /// 44 wide, 8 in from the edge, centered on the anchor and clamped 12 inside the visible frame.
    public var rail: CGRect { placed(rightRail) }

    private var rightRail: CGRect {
        let railHeight = 2 * Self.railPadding + CGFloat(toolCount) * Self.toolHeight
        let y = clampedY(anchorY - railHeight / 2, length: railHeight)
        return CGRect(x: Self.width - Self.edgeInset - Self.railWidth, y: y, width: Self.railWidth, height: railHeight)
    }

    public func toolFrame(_ index: Int) -> CGRect {
        CGRect(x: rail.minX, y: rail.minY + Self.railPadding + CGFloat(index) * Self.toolHeight,
               width: Self.railWidth, height: Self.toolHeight)
    }

    /// The tool under a pointer. The x range is the rail widened by 10 each side; y must be inside the rail, and the
    /// 12 pt padding rows count as the nearest tool. Nil on an empty rail.
    public func toolIndex(at point: CGPoint) -> Int? {
        guard toolCount > 0 else { return nil }
        let r = rail
        guard point.x >= r.minX - Self.pointerSlop, point.x <= r.maxX + Self.pointerSlop,
              point.y >= r.minY, point.y <= r.maxY else { return nil }
        let raw = Int(((point.y - r.minY - Self.railPadding) / Self.toolHeight).rounded(.down))
        return min(max(raw, 0), toolCount - 1)
    }

    /// The row nearest a height, whatever the x: rows inside the rail as `toolIndex(at:)` counts them, and the first
    /// or last tool above or below the rail. What a dwell selects, since the hot zone reaches past the rail's ends on a
    /// short rail (final review 2026-11-10). Nil on an empty rail.
    public func toolIndex(nearestY y: CGFloat) -> Int? {
        guard toolCount > 0 else { return nil }
        let raw = Int(((y - rail.minY - Self.railPadding) / Self.toolHeight).rounded(.down))
        return min(max(raw, 0), toolCount - 1)
    }

    /// The label's anchor, y the tool's center: on the right edge x is its trailing edge, 10 left of the rail; on the
    /// left edge x is its leading edge, 10 right of the rail.
    public func labelCenter(for index: Int) -> CGPoint {
        let y = toolFrame(index).midY
        return side == .left ? CGPoint(x: rail.maxX + Self.labelGap, y: y) : CGPoint(x: rail.minX - Self.labelGap, y: y)
    }

    /// The card beside a tool: 12 into the screen from the rail, top 8 above the tool, clamped 12 inside the visible
    /// frame and shortened when taller than the room.
    public func card(for index: Int, height cardHeight: CGFloat) -> CGRect {
        let room = max(0, height - 2 * Self.screenMargin)
        let h = min(cardHeight, Self.cardMaxHeight, room)
        let y = clampedY(toolFrame(index).minY - Self.cardLift, length: h)
        return placed(CGRect(x: rightRail.minX - Self.cardGap - Self.cardWidth, y: y, width: Self.cardWidth, height: h))
    }

    /// The chip frames, centred on the rail's column (10 pt in from the edge; Isaac 2026-11-11). Each Bool says whether that chip is a notice (52 tall, else 40).
    /// `above` stacks upward from 6 over the handle bounds, nearest first; `below` stacks downward from 6 under them.
    /// A chip that would come within 12 pt of the visible frame's top or bottom is left out with every chip after it:
    /// the lists run highest ranked first, so the lowest ranked go (Edge Rail step 3, 2026-11-11).
    public func chipFrames(above: [Bool], below: [Bool]) -> (above: [CGRect], below: [CGRect]) {
        let bounds = handleBounds
        let x = Self.width - Self.edgeInset - Self.railWidth / 2 - Self.chipWidth / 2
        func length(_ isNotice: Bool) -> CGFloat { isNotice ? Self.noticeChipHeight : Self.chipHeight }
        var upper: [CGRect] = []
        var top = bounds.minY - Self.chipGap
        for isNotice in above {
            let y = top - length(isNotice)
            guard y >= Self.screenMargin else { break }
            upper.append(placed(CGRect(x: x, y: y, width: Self.chipWidth, height: length(isNotice))))
            top = y - Self.chipGap
        }
        var lower: [CGRect] = []
        var next = bounds.maxY + Self.chipGap
        for isNotice in below {
            let end = next + length(isNotice)
            guard end <= height - Self.screenMargin else { break }
            lower.append(placed(CGRect(x: x, y: next, width: Self.chipWidth, height: length(isNotice))))
            next = end + Self.chipGap
        }
        return (upper, lower)
    }

    /// The same side with the handle within half a point: a drop that lands here changes nothing, so nothing is
    /// written (review of feat/rail-drag, 2026-11-11).
    public func isSamePlace(as other: EdgeRailMetrics) -> Bool {
        side == other.side && abs(anchorY - other.anchorY) < 0.5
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
