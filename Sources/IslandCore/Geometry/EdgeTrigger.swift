import CoreGraphics

/// Which screen edges open the edge rail when the pointer pushes against them (edge trigger design, 2026-11-17). All
/// values are AppKit screen points, y up.
///
/// An edge only triggers where it is free: not shared with another screen, where the pointer would cross over rather
/// than stop, and not inset by the Dock, where the pointer meets the Dock's strip first.
public enum EdgeTrigger {
    /// How close to the screen edge the pointer counts as pushing against it.
    public static let edgeSlop: CGFloat = 2

    /// The y ranges along each side that trigger, ascending; a side with none maps to `[]`. A side is dropped when the
    /// visible frame is inset on it by more than half a point (the Dock). Another screen touches the right edge when
    /// its left edge is within a point of this frame's right edge, and the left edge likewise; the y overlap of that
    /// screen with the visible range is removed, widened by a point on each end so that screen's own top or bottom row
    /// never matches. A span left with no width is dropped.
    public static func spans(frame: CGRect, visible: CGRect, others: [CGRect]) -> [EdgeSide: [ClosedRange<CGFloat>]] {
        let full = visible.minY...visible.maxY
        func free(touching touches: (CGRect) -> Bool) -> [ClosedRange<CGFloat>] {
            var ranges = [full]
            for other in others where touches(other) {
                let cutLow = max(other.minY - 1, full.lowerBound)
                let cutHigh = min(other.maxY + 1, full.upperBound)
                guard cutLow <= cutHigh else { continue }
                ranges = ranges.flatMap { range -> [ClosedRange<CGFloat>] in
                    guard cutLow <= range.upperBound, cutHigh >= range.lowerBound else { return [range] }
                    var kept: [ClosedRange<CGFloat>] = []
                    if range.lowerBound < cutLow { kept.append(range.lowerBound...cutLow) }
                    if cutHigh < range.upperBound { kept.append(cutHigh...range.upperBound) }
                    return kept
                }
            }
            return ranges.filter { $0.lowerBound < $0.upperBound }
        }
        let left = visible.minX > frame.minX + 0.5 ? [] : free { abs($0.maxX - frame.minX) <= 1 }
        let right = visible.maxX < frame.maxX - 0.5 ? [] : free { abs($0.minX - frame.maxX) <= 1 }
        return [.left: left, .right: right]
    }

    /// The whole-side rule for a display that keeps its top island (any display edge, 2026-11-18: "any edge except
    /// joined edges"). A side that touches another screen anywhere is emptied, not trimmed to the free part: the
    /// touch test is the one `spans` uses (that screen's opposite edge within a point of this side), and the other
    /// screen must also overlap `frame` in y, so one that meets only at a corner leaves the side alone. Edge displays
    /// keep the partial spans from `spans`.
    public static func wholeSides(_ spans: [EdgeSide: [ClosedRange<CGFloat>]], frame: CGRect,
                                  others: [CGRect]) -> [EdgeSide: [ClosedRange<CGFloat>]] {
        func joined(touching touches: (CGRect) -> Bool) -> Bool {
            others.contains { touches($0) && $0.minY < frame.maxY && $0.maxY > frame.minY }
        }
        var whole = spans
        if joined(touching: { abs($0.maxX - frame.minX) <= 1 }) { whole[.left] = [] }
        if joined(touching: { abs($0.minX - frame.maxX) <= 1 }) { whole[.right] = [] }
        return whole
    }

    /// Whether any side has a free span, so a push on some edge can open the rail.
    public static func hasFreeEdge(_ spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool {
        spans.values.contains { !$0.isEmpty }
    }

    /// Whether a display gets a rail at all. A display without a top island always does. A display that keeps its top
    /// island gets one only for a free edge to push, since otherwise the rail would have no way to open.
    public static func wantsRail(islandOnTop: Bool, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool {
        !islandOnTop || hasFreeEdge(spans)
    }

    /// Whether the rest rail is hidden (Isaac 2026-11-18: "the rail still shows, that should be hidden"). On a display
    /// with a top island it always is, because that island already shows the live activities. Otherwise only in tab
    /// mode, whenever a push on a free edge can open the rail. With no free edge the tab stays, so the rail is never
    /// out of reach; the rings rail shows, since it carries live activities.
    public static func hidesRest(islandOnTop: Bool, tabbed: Bool, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> Bool {
        islandOnTop || (tabbed && hasFreeEdge(spans))
    }

    /// The side the pointer pushes against: inside `frame`, within `edgeSlop` of its left or right edge, and inside one
    /// of that side's spans. Nil anywhere else, including on another screen.
    public static func side(at p: CGPoint, frame: CGRect, spans: [EdgeSide: [ClosedRange<CGFloat>]]) -> EdgeSide? {
        guard p.y >= frame.minY, p.y <= frame.maxY else { return nil }
        let side: EdgeSide
        if p.x >= frame.minX, p.x <= frame.minX + edgeSlop {
            side = .left
        } else if p.x >= frame.maxX - edgeSlop, p.x <= frame.maxX {
            side = .right
        } else {
            return nil
        }
        return spans[side]?.contains { $0.contains(p.y) } == true ? side : nil
    }
}
