import SwiftUI
import IslandCore

/// The island outline: continuous (squircle) corners, separate top and bottom radii, animatable.
///
/// `topFlare` is notch style only. When it is zero the path is exactly a rounded rect, so the top
/// corners are the same continuous (squircle) style as the bottom ones. When it is greater than zero
/// the top corners stop rounding inward and instead flare outward: the path extends `topFlare` beyond
/// each side at the very top, then curves back in to meet the sides on a quarter-circle Bezier, the way
/// a real notch meets the bezel around a camera housing. The bottom corners are unaffected either way,
/// and stay continuous: `path(in:)` splices their curve elements straight out of a reference
/// `UnevenRoundedRectangle` built with the same bottom radius, instead of hand-rolling a different curve.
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
        let minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
        let topLeftTip = CGPoint(x: minX - flare, y: minY)
        let topRightTip = CGPoint(x: maxX + flare, y: minY)
        let leftShoulder = CGPoint(x: minX, y: minY + flare)
        let rightShoulder = CGPoint(x: maxX, y: minY + flare)

        // The bottom two corners must curve exactly like every floating shape's continuous (squircle)
        // corners, not a hand-rolled circular arc, so this borrows the curve rather than deriving it:
        // a reference rect with the same bottom radius and its top radii collapsed to zero, walked with
        // `Path.forEach` to pull out just the two bottom corners' curve elements below.
        let reference = UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: b,
                                                bottomTrailingRadius: b, topTrailingRadius: 0,
                                                style: .continuous).path(in: rect)
        // The reference path is: move, line (top edge), line (right side), [bottom-right corner
        // curves], line (bottom edge), [bottom-left corner curves], line (left side), close. Counting
        // the plain lines tells us which corner's curve elements we're looking at.
        var lineCount = 0
        var bottomRightCorner: [Path.Element] = []
        var bottomLeftCorner: [Path.Element] = []
        reference.forEach { element in
            if case .line = element {
                lineCount += 1
                return
            }
            switch lineCount {
            case 2: bottomRightCorner.append(element)
            case 3: bottomLeftCorner.append(element)
            default: break
            }
        }

        var path = Path()
        path.move(to: topLeftTip)
        path.addLine(to: topRightTip)
        // Concave shoulder on the right: the quadratic control point at (maxX + flare, minY + flare) is
        // the standard Bezier approximation of the quarter circle centered on the shape's true top-right
        // corner, curving the boundary away from the fill so it flares outward instead of rounding in.
        path.addQuadCurve(to: rightShoulder, control: CGPoint(x: maxX + flare, y: minY + flare))
        path.addLine(to: CGPoint(x: maxX, y: maxY - b))
        path.appendElements(bottomRightCorner)
        path.addLine(to: CGPoint(x: minX + b, y: maxY))
        path.appendElements(bottomLeftCorner)
        path.addLine(to: leftShoulder)
        // Mirrored concave shoulder on the left.
        path.addQuadCurve(to: topLeftTip, control: CGPoint(x: minX - flare, y: minY + flare))
        path.closeSubpath()
        return path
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

