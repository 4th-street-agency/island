import SwiftUI
import IslandCore

/// The island outline: continuous (squircle) corners, separate top and bottom radii, animatable.
///
/// `topFlare` is notch style only. When it is zero the path is exactly a rounded rect, so the top
/// corners are the same continuous (squircle) style as the bottom ones. When it is greater than zero
/// the top corners stop rounding inward and instead flare outward: each side curves out on a concave
/// quarter circle of radius `topFlare` until it runs tangent into the top edge, `topFlare` beyond the
/// side, the way a real notch meets the bezel around a camera housing.
///
/// The bottom corners stay continuous either way: `path(in:)` splices their curve elements straight out
/// of a reference `UnevenRoundedRectangle` built with the same bottom radius, found by where they sit
/// rather than by their position in the element list. If the reference ever has a shape this code does
/// not recognise, it falls back to a union of the reference and the flared top strip, which is still
/// closed and continuous, so a corner is never drawn sharp or kinked.
struct IslandShape: Shape {
    var top: CGFloat
    var bottom: CGFloat
    var topFlare: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(top, AnimatablePair(bottom, topFlare)) }
        set {
            top = newValue.first
            bottom = newValue.second.first
            topFlare = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let limit = min(rect.width, rect.height) / 2
        let b = min(bottom, limit)
        guard topFlare > 0 else {
            let t = min(top, limit)
            return UnevenRoundedRectangle(topLeadingRadius: t, bottomLeadingRadius: b,
                                          bottomTrailingRadius: b, topTrailingRadius: t,
                                          style: .continuous).path(in: rect)
        }

        let flare = min(topFlare, rect.width / 2, rect.height / 2)
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY
        let shoulderY = minY + flare
        // A reference rect with the same continuous bottom radius and its top radii collapsed to zero.
        let reference = Self.bottomReference(in: rect, radius: b)

        guard let corners = Self.bottomCorners(of: reference, in: rect, radius: b), corners.fit(below: shoulderY) else {
            return reference.union(Self.flareStrip(in: rect, flare: flare))
        }
        var path = Path()
        path.move(to: CGPoint(x: minX - flare, y: minY))
        path.addLine(to: CGPoint(x: maxX + flare, y: minY))
        Self.addRightShoulder(to: &path, in: rect, flare: flare)
        path.addLine(to: corners.right.start)
        path.appendElements(corners.right.elements)
        path.addLine(to: corners.left.start)
        path.appendElements(corners.left.elements)
        path.addLine(to: CGPoint(x: minX, y: shoulderY))
        Self.addLeftShoulder(to: &path, in: rect, flare: flare)
        path.closeSubpath()
        return path
    }

    static func bottomReference(in rect: CGRect, radius: CGFloat) -> Path {
        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: radius,
                               bottomTrailingRadius: radius, topTrailingRadius: 0,
                               style: .continuous).path(in: rect)
    }

    /// One corner's curve elements as they appear in the reference path, with the point they start from.
    struct CornerRun {
        var start: CGPoint
        var end: CGPoint
        var elements: [Path.Element]
    }

    struct BottomCorners {
        var right: CornerRun
        var left: CornerRun

        /// The hand-built path reaches each corner along a straight edge, so the right corner must start on
        /// the right side below the shoulder, the left corner must start on the bottom edge to the left of
        /// where the right one ended, and the left one must end on the left side below the shoulder.
        func fit(below shoulderY: CGFloat) -> Bool {
            right.start.y >= shoulderY && left.end.y >= shoulderY && left.start.x <= right.end.x
        }
    }

    /// Finds the bottom-right and bottom-left corner curves in `reference` by geometry: the run of curve
    /// elements that leaves the right side and lands on the bottom edge, and the run that leaves the
    /// bottom edge and lands on the left side. Nil when either is missing while `radius` is above zero,
    /// which sends `path(in:)` to its fallback.
    static func bottomCorners(of reference: Path, in rect: CGRect, radius: CGFloat) -> BottomCorners? {
        guard radius > 0 else {
            let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY), bottomLeft = CGPoint(x: rect.minX, y: rect.maxY)
            return BottomCorners(right: CornerRun(start: bottomRight, end: bottomRight, elements: []),
                                 left: CornerRun(start: bottomLeft, end: bottomLeft, elements: []))
        }
        var runs: [CornerRun] = []
        var current = CGPoint.zero
        var subpathStart = CGPoint.zero
        var run: CornerRun?
        func endRun() {
            if let finished = run { runs.append(finished) }
            run = nil
        }
        reference.forEach { element in
            switch element {
            case .move(let to):
                endRun()
                current = to
                subpathStart = to
            case .line(let to):
                endRun()
                current = to
            case .closeSubpath:
                endRun()
                current = subpathStart
            case .quadCurve(let to, _), .curve(let to, _, _):
                if run == nil { run = CornerRun(start: current, end: current, elements: []) }
                run?.elements.append(element)
                run?.end = to
                current = to
            }
        }
        endRun()

        let tolerance: CGFloat = 0.01
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= tolerance }
        let right = runs.first { near($0.start.x, rect.maxX) && near($0.end.y, rect.maxY) && $0.start.y < rect.maxY - tolerance }
        let left = runs.first { near($0.start.y, rect.maxY) && near($0.end.x, rect.minX) && $0.end.y < rect.maxY - tolerance }
        guard let right, let left, !right.elements.isEmpty, !left.elements.isEmpty else { return nil }
        return BottomCorners(right: right, left: left)
    }

    /// Circle-approximating cubic handle length for a quarter circle, as a fraction of the radius.
    private static let quarterCircle: CGFloat = 0.5523

    /// Concave right shoulder: from the flare's tip on the top edge, a quarter circle centered at
    /// (maxX + flare, minY + flare) curves down into the right side, tangent to both.
    private static func addRightShoulder(to path: inout Path, in rect: CGRect, flare: CGFloat) {
        let k = flare * quarterCircle
        path.addCurve(to: CGPoint(x: rect.maxX, y: rect.minY + flare),
                      control1: CGPoint(x: rect.maxX + flare - k, y: rect.minY),
                      control2: CGPoint(x: rect.maxX, y: rect.minY + flare - k))
    }

    /// Mirrored concave left shoulder, drawn from the left side up to the flare's tip on the top edge.
    private static func addLeftShoulder(to path: inout Path, in rect: CGRect, flare: CGFloat) {
        let k = flare * quarterCircle
        path.addCurve(to: CGPoint(x: rect.minX - flare, y: rect.minY),
                      control1: CGPoint(x: rect.minX, y: rect.minY + flare - k),
                      control2: CGPoint(x: rect.minX - flare + k, y: rect.minY))
    }

    /// The flared top strip on its own: the top edge, both concave shoulders, closed across at shoulder
    /// height. Unioned with the reference in the fallback, its bottom edge disappears inside the body.
    static func flareStrip(in rect: CGRect, flare: CGFloat) -> Path {
        var strip = Path()
        strip.move(to: CGPoint(x: rect.minX - flare, y: rect.minY))
        strip.addLine(to: CGPoint(x: rect.maxX + flare, y: rect.minY))
        addRightShoulder(to: &strip, in: rect, flare: flare)
        strip.addLine(to: CGPoint(x: rect.minX, y: rect.minY + flare))
        addLeftShoulder(to: &strip, in: rect, flare: flare)
        strip.closeSubpath()
        return strip
    }
}

private extension Path {
    /// Replays a reference path's elements onto this path, so a corner drawn by an
    /// `UnevenRoundedRectangle` can be spliced verbatim into a hand-built outline.
    mutating func appendElements(_ elements: [Path.Element]) {
        for element in elements {
            switch element {
            case .move(let to): move(to: to)
            case .line(let to): addLine(to: to)
            case .quadCurve(let to, let control): addQuadCurve(to: to, control: control)
            case .curve(let to, let control1, let control2): addCurve(to: to, control1: control1, control2: control2)
            case .closeSubpath: closeSubpath()
            }
        }
    }
}

/// The island outline at `size`, top-centered in whatever rect it fills. Size and corners are animatable data,
/// so the clip and hit area follow the island's spring inside a container whose frame never changes.
struct IslandCutout: Shape {
    var size: CGSize
    var corners: IslandCorners

    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>>> {
        get {
            AnimatablePair(AnimatablePair(size.width, size.height),
                           AnimatablePair(corners.top, AnimatablePair(corners.bottom, corners.topFlare)))
        }
        set {
            size = CGSize(width: newValue.first.first, height: newValue.first.second)
            corners = IslandCorners(top: newValue.second.first,
                                    bottom: newValue.second.second.first,
                                    topFlare: newValue.second.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        IslandShape(top: corners.top, bottom: corners.bottom, topFlare: corners.topFlare)
            .path(in: CGRect(x: rect.midX - size.width / 2, y: rect.minY, width: size.width, height: size.height))
    }
}

