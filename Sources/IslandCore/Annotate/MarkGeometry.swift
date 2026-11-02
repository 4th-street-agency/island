import CoreGraphics
import Foundation

public enum MarkHandle: Hashable, Sendable {
    case start, end, bend
    /// 0 top-left, 1 top, 2 top-right, 3 right, 4 bottom-right, 5 bottom, 6 bottom-left, 7 left (y grows down).
    case box(Int)
}

/// How much of a mark a press grabs (Isaac 2026-10-07, A). The Select tool grabs boxes and ellipses anywhere inside;
/// a drawing tool grabs only their outline (and only the edge of a spotlight, blur or pixelate box), so new marks can
/// still be drawn inside them. Filled boxes, texts and counters are grabbed anywhere either way.
public enum MarkHitReach: Equatable, Sendable {
    case outline, area

    public static func forTool(_ tool: MarkTool) -> MarkHitReach { tool == .pointer ? .area : .outline }
}

/// A text mark's bounds come from the app's font metrics; IslandCore takes them as a function.
public typealias TextBounds = (Mark) -> CGRect

/// Geometry of marks (spec "Marks" and "Editing"). Points are the capture's, y grows down.
public enum MarkGeometry {
    public static let hitTolerance: CGFloat = 6

    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    public static func distance(_ p: CGPoint, toSegmentFrom a: CGPoint, to b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    /// The points a stroked path passes through: a curved arrow is sampled, a polyline is itself.
    public static func polyline(of mark: Mark) -> [CGPoint]? {
        switch mark.shape {
        case .arrow(let start, let end, let bend, _):
            guard let bend else { return [start, end] }
            return (0...24).map { step in
                let t = CGFloat(step) / 24
                let u = 1 - t
                return CGPoint(x: u * u * start.x + 2 * u * t * bend.x + t * t * end.x,
                               y: u * u * start.y + 2 * u * t * bend.y + t * t * end.y)
            }
        case .line(let start, let end): return [start, end]
        case .pencil(let points), .highlighter(let points): return points
        default: return nil
        }
    }

    /// The stroke's drawn width (the highlighter is 4x).
    public static func strokeWidth(of mark: Mark) -> CGFloat {
        if case .highlighter = mark.shape { return mark.width.stroke * 4 }
        return mark.width.stroke
    }

    public static func bounds(of mark: Mark, textBounds: TextBounds) -> CGRect {
        let half = strokeWidth(of: mark) / 2
        switch mark.shape {
        case .rectangle(let rect, _), .ellipse(let rect):
            return rect.insetBy(dx: -half, dy: -half)
        case .spotlight(let rect), .blur(let rect), .pixelate(let rect):
            return rect
        case .text:
            return textBounds(mark)
        case .counter(let center, _):
            let d = mark.width.counterDiameter
            return CGRect(x: center.x - d / 2, y: center.y - d / 2, width: d, height: d)
        default:
            let points = polyline(of: mark) ?? []
            guard let first = points.first else { return .null }
            var rect = CGRect(origin: first, size: .zero)
            for point in points.dropFirst() { rect = rect.union(CGRect(origin: point, size: .zero)) }
            return rect.insetBy(dx: -half, dy: -half)
        }
    }

    /// What a drag must redraw around a mark, in image points: its bounds, widened for an arrow head (4 x stroke + 6
    /// long), the ringed arrow's ring and round caps.
    public static func redrawBounds(of mark: Mark, textBounds: TextBounds) -> CGRect {
        let rect = bounds(of: mark, textBounds: textBounds)
        guard !rect.isNull else { return rect }
        let room = 4 * mark.width.stroke + 6 + strokeWidth(of: mark)
        return rect.insetBy(dx: -room, dy: -room)
    }

    /// A spotlight dims the whole image outside it, so drawing or moving one changes everything.
    public static func redrawsEverything(_ mark: Mark) -> Bool {
        if case .spotlight = mark.shape { return true }
        return false
    }

    /// How close, in view points, a press must be to a selected mark's handle to reshape it.
    public static let handleReach: CGFloat = 9

    /// The topmost mark within `hitTolerance` view points of `point`: the last in draw order. `viewScale` is view points
    /// per image point (the canvas's zoom), so the reach is the same on screen at any zoom (stress test: a fixed 6 image
    /// points was 2 view points at fit scale on an 8K capture, and 24 at 400%).
    public static func hitTest(_ point: CGPoint, in document: MarkDocument, textBounds: TextBounds,
                               reach mode: MarkHitReach, viewScale: CGFloat = 1) -> UUID? {
        let tolerance = hitTolerance / max(viewScale, 0.01)
        return document.drawOrder.reversed().first {
            hits(point, $0, textBounds: textBounds, mode: mode, tolerance: tolerance)
        }?.id
    }

    private static func hits(_ p: CGPoint, _ mark: Mark, textBounds: TextBounds, mode: MarkHitReach,
                             tolerance hitTolerance: CGFloat) -> Bool {
        let reach = hitTolerance + strokeWidth(of: mark) / 2
        /// Within `band` of the rect's edge, or anywhere inside it when `inside`.
        func box(_ rect: CGRect, band: CGFloat, inside: Bool) -> Bool {
            guard rect.insetBy(dx: -band, dy: -band).contains(p) else { return false }
            return inside || !rect.insetBy(dx: band, dy: band).contains(p)
        }
        switch mark.shape {
        case .rectangle(let rect, let filled):
            return box(rect, band: reach, inside: filled || mode == .area)
        case .ellipse(let rect):
            guard rect.width > 0, rect.height > 0 else { return false }
            let nx = (p.x - rect.midX) / (rect.width / 2)
            let ny = (p.y - rect.midY) / (rect.height / 2)
            let r = (nx * nx + ny * ny).squareRoot()
            let scale = min(rect.width, rect.height) / 2
            if mode == .area && r <= 1 { return true }
            return abs(r - 1) * scale <= reach
        case .spotlight(let rect), .blur(let rect), .pixelate(let rect):
            if mode == .area { return rect.contains(p) }
            return box(rect, band: hitTolerance, inside: false)
        case .text:
            return textBounds(mark).insetBy(dx: -hitTolerance, dy: -hitTolerance).contains(p)
        case .counter(let center, _):
            return hypot(p.x - center.x, p.y - center.y) <= mark.width.counterDiameter / 2 + hitTolerance
        default:
            let points = polyline(of: mark) ?? []
            if points.count == 1 { return hypot(p.x - points[0].x, p.y - points[0].y) <= reach }
            return zip(points, points.dropFirst()).contains { distance(p, toSegmentFrom: $0, to: $1) <= reach }
        }
    }

    public static func handles(of mark: Mark) -> [MarkHandle] {
        switch mark.shape {
        case .arrow(_, _, let bend, _): return bend == nil ? [.start, .end] : [.start, .end, .bend]
        case .line: return [.start, .end]
        case .rectangle, .ellipse, .spotlight, .blur, .pixelate: return (0..<8).map { .box($0) }
        case .pencil, .highlighter, .text, .counter: return []
        }
    }

    private static func boxRect(of mark: Mark) -> CGRect? {
        switch mark.shape {
        case .rectangle(let rect, _), .ellipse(let rect), .spotlight(let rect), .blur(let rect), .pixelate(let rect):
            return rect
        default: return nil
        }
    }

    public static func position(of handle: MarkHandle, in mark: Mark) -> CGPoint {
        switch (handle, mark.shape) {
        case (.start, .arrow(let start, _, _, _)), (.start, .line(let start, _)): return start
        case (.end, .arrow(_, let end, _, _)), (.end, .line(_, let end)): return end
        case (.bend, .arrow(_, _, let bend?, _)): return bend
        case (.box(let index), _):
            guard let r = boxRect(of: mark) else { return .zero }
            let xs = [r.minX, r.midX, r.maxX, r.maxX, r.maxX, r.midX, r.minX, r.minX]
            let ys = [r.minY, r.minY, r.minY, r.midY, r.maxY, r.maxY, r.maxY, r.midY]
            return CGPoint(x: xs[index], y: ys[index])
        default: return .zero
        }
    }

    /// `mark` with `handle` dragged to `point`; `square` keeps a box's sides equal (Shift).
    public static func reshaped(_ mark: Mark, handle: MarkHandle, to point: CGPoint, square: Bool) -> Mark {
        var next = mark
        switch (handle, mark.shape) {
        case (.start, .arrow(_, let end, let bend, let style)): next.shape = .arrow(start: point, end: end, bend: bend, style: style)
        case (.end, .arrow(let start, _, let bend, let style)): next.shape = .arrow(start: start, end: point, bend: bend, style: style)
        case (.bend, .arrow(let start, let end, _, let style)): next.shape = .arrow(start: start, end: end, bend: point, style: style)
        case (.start, .line(_, let end)): next.shape = .line(start: point, end: end)
        case (.end, .line(let start, _)): next.shape = .line(start: start, end: point)
        case (.box(let index), _):
            guard let r = boxRect(of: mark) else { return mark }
            var minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
            if [0, 6, 7].contains(index) { minX = point.x }
            if [2, 3, 4].contains(index) { maxX = point.x }
            if [0, 1, 2].contains(index) { minY = point.y }
            if [4, 5, 6].contains(index) { maxY = point.y }
            var rect = CGRect(x: min(minX, maxX), y: min(minY, maxY), width: abs(maxX - minX), height: abs(maxY - minY))
            if square {
                let side = max(rect.width, rect.height)
                let anchorX = [0, 6, 7].contains(index) ? r.maxX : r.minX
                let anchorY = [0, 1, 2].contains(index) ? r.maxY : r.minY
                rect = CGRect(x: point.x < anchorX ? anchorX - side : anchorX,
                              y: point.y < anchorY ? anchorY - side : anchorY, width: side, height: side)
            }
            next.shape = withBox(mark.shape, rect)
        default:
            return mark
        }
        return next
    }

    private static func withBox(_ shape: MarkShape, _ rect: CGRect) -> MarkShape {
        switch shape {
        case .rectangle(_, let filled): return .rectangle(rect, filled: filled)
        case .ellipse: return .ellipse(rect)
        case .spotlight: return .spotlight(rect)
        case .blur: return .blur(rect)
        case .pixelate: return .pixelate(rect)
        default: return shape
        }
    }

    public static func moved(_ mark: Mark, by delta: CGVector) -> Mark {
        func shift(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x + delta.dx, y: p.y + delta.dy) }
        func shift(_ r: CGRect) -> CGRect { r.offsetBy(dx: delta.dx, dy: delta.dy) }
        var next = mark
        switch mark.shape {
        case .arrow(let start, let end, let bend, let style):
            next.shape = .arrow(start: shift(start), end: shift(end), bend: bend.map(shift), style: style)
        case .rectangle(let r, let filled): next.shape = .rectangle(shift(r), filled: filled)
        case .ellipse(let r): next.shape = .ellipse(shift(r))
        case .line(let start, let end): next.shape = .line(start: shift(start), end: shift(end))
        case .pencil(let points): next.shape = .pencil(points.map(shift))
        case .highlighter(let points): next.shape = .highlighter(points.map(shift))
        case .text(let origin, let string, let style): next.shape = .text(origin: shift(origin), string: string, style: style)
        case .counter(let center, let number): next.shape = .counter(center: shift(center), number: number)
        case .spotlight(let r): next.shape = .spotlight(shift(r))
        case .blur(let r): next.shape = .blur(shift(r))
        case .pixelate(let r): next.shape = .pixelate(shift(r))
        }
        return next
    }
}

extension MarkGeometry {
    /// `b` moved onto the nearest 45° ray from `a`, keeping its distance (Shift on arrows and lines).
    public static func snapped45(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let length = hypot(dx, dy)
        guard length > 0 else { return b }
        let step = CGFloat.pi / 4
        let angle = (atan2(dy, dx) / step).rounded() * step
        let x = a.x + length * cos(angle), y = a.y + length * sin(angle)
        // Exact zeros on the axes, so 0° and 90° are not off by a rounding error.
        return CGPoint(x: abs(x - a.x) < 1e-9 ? a.x : x, y: abs(y - a.y) < 1e-9 ? a.y : y)
    }

    /// The far corner of a square from `a` toward `b`, its side the longer of the two (Shift on boxes).
    public static func squared(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let side = max(abs(b.x - a.x), abs(b.y - a.y))
        return CGPoint(x: a.x + (b.x < a.x ? -side : side), y: a.y + (b.y < a.y ? -side : side))
    }

    /// The curved arrow's control point: the midpoint, moved 20% of the length off the line, to the left of
    /// start-to-end.
    public static func defaultBend(start: CGPoint, end: CGPoint) -> CGPoint {
        let dx = end.x - start.x, dy = end.y - start.y
        return CGPoint(x: (start.x + end.x) / 2 + dy * 0.2, y: (start.y + end.y) / 2 - dx * 0.2)
    }

    /// Drops every point closer than `minimum` to the last one kept; the last point is always kept.
    public static func thinned(_ points: [CGPoint], minimum: CGFloat = 1.5) -> [CGPoint] {
        guard var last = points.first else { return [] }
        var kept = [last]
        for point in points.dropFirst() where hypot(point.x - last.x, point.y - last.y) >= minimum {
            kept.append(point)
            last = point
        }
        if let end = points.last, kept.last != end, kept.count > 1 { kept[kept.count - 1] = end }
        return kept
    }

    /// Chaikin corner cutting: each segment becomes its 1/4 and 3/4 points, and the two ends stay (2n points for n).
    public static func chaikin(_ points: [CGPoint], passes: Int = 2) -> [CGPoint] {
        guard points.count > 2, passes > 0 else { return points }
        var current = points
        for _ in 0..<passes {
            var next = [current[0]]
            for (a, b) in zip(current, current.dropFirst()) {
                next.append(CGPoint(x: 0.75 * a.x + 0.25 * b.x, y: 0.75 * a.y + 0.25 * b.y))
                next.append(CGPoint(x: 0.25 * a.x + 0.75 * b.x, y: 0.25 * a.y + 0.75 * b.y))
            }
            next.append(current[current.count - 1])
            current = next
        }
        return current
    }

    /// What a pencil or highlighter stroke keeps when it ends.
    public static func smoothed(_ points: [CGPoint]) -> [CGPoint] {
        chaikin(thinned(points), passes: 2)
    }

    public static func pixelateBlock(for rect: CGRect) -> CGFloat {
        max(10, min(rect.width, rect.height) / 12)
    }

    /// A crop dragged from `a` to `b`: on the image, and with `aspect` (width / height) when Shift locks it.
    public static func cropRect(from a: CGPoint, to b: CGPoint, imageSize: CGSize, aspect: CGFloat?) -> CGRect {
        let bounds = CGRect(origin: .zero, size: imageSize)
        var rect = MarkGeometry.rect(from: a, to: b)
        if let aspect, aspect > 0 {
            if rect.width / aspect >= rect.height { rect.size.height = rect.width / aspect }
            else { rect.size.width = rect.height * aspect }
            if b.x < a.x { rect.origin.x = a.x - rect.width }
            if b.y < a.y { rect.origin.y = a.y - rect.height }
        }
        let clamped = rect.intersection(bounds)
        return clamped.isNull ? .zero : clamped
    }
}
