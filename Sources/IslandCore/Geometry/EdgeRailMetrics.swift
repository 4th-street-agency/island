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

/// Every frame of the right-edge rail, in points. Window local, top left origin; the window is `width` wide and as
/// tall as the visible frame, flush right (Edge Rail spec, 2026-11-10).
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
    static let anchorMargin: CGFloat = 40
    static let labelGap: CGFloat = 10
    static let cardGap: CGFloat = 12
    static let cardLift: CGFloat = 8
    static let pointerSlop: CGFloat = 10

    public var height: CGFloat
    public var toolCount: Int
    /// Where the handle sits as a fraction of the height; the middle until dragging lands.
    public var anchor: CGFloat

    public init(height: CGFloat, toolCount: Int, anchor: CGFloat = 0.5) {
        self.height = height
        self.toolCount = max(0, toolCount)
        self.anchor = anchor
    }

    /// The handle's vertical center, kept 40 pt clear of the top and bottom.
    public var anchorY: CGFloat {
        let lower = Self.anchorMargin
        let upper = max(lower, height - Self.anchorMargin)
        return min(max(height * anchor, lower), upper)
    }

    public var handle: CGRect {
        CGRect(x: Self.width - Self.handleSize.width, y: anchorY - Self.handleSize.height / 2,
               width: Self.handleSize.width, height: Self.handleSize.height)
    }

    /// The handle plus its flares: the frame the sloped tab is drawn in, 8 taller above and below, same width.
    public var handleBounds: CGRect {
        handle.insetBy(dx: 0, dy: -Self.handleFlare)
    }

    /// The strip that wakes the rail: the handle's height plus 32 above and below.
    public var hotZone: CGRect {
        CGRect(x: Self.width - Self.hotZoneWidth, y: handle.minY - Self.hotZoneReach,
               width: Self.hotZoneWidth, height: Self.handleSize.height + 2 * Self.hotZoneReach)
    }

    /// 44 wide, 8 in from the edge, centered on the anchor and clamped 12 inside the visible frame.
    public var rail: CGRect {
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

    /// The label's anchor: x is its trailing edge, 10 left of the rail; y is the tool's center.
    public func labelCenter(for index: Int) -> CGPoint {
        CGPoint(x: rail.minX - Self.labelGap, y: toolFrame(index).midY)
    }

    /// The card beside a tool: 12 left of the rail, top 8 above the tool, clamped 12 inside the visible frame and
    /// shortened when taller than the room.
    public func card(for index: Int, height cardHeight: CGFloat) -> CGRect {
        let room = max(0, height - 2 * Self.screenMargin)
        let h = min(cardHeight, Self.cardMaxHeight, room)
        let y = clampedY(toolFrame(index).minY - Self.cardLift, length: h)
        return CGRect(x: rail.minX - Self.cardGap - Self.cardWidth, y: y, width: Self.cardWidth, height: h)
    }

    private func clampedY(_ y: CGFloat, length: CGFloat) -> CGFloat {
        let lower = Self.screenMargin
        let upper = max(lower, height - Self.screenMargin - length)
        return min(max(y, lower), upper)
    }
}
