import SwiftUI
import IslandCore

/// The slim rail's silhouette (rail rings design, 2026-11-13): 36 wide and flush with the screen edge, a top shoulder
/// 54 along the edge, a body of `bodyHeight`, and a bottom shoulder 54 along the edge. Each shoulder is one cubic S
/// with a vertical tangent at both ends (`EdgeRailMetrics.topShoulder` and `bottomShoulder`, Isaac's "better" curve
/// from the prototype), so it leaves the edge and meets the inner face with no corner.
///
/// Drawn for the right edge in a rect 36 wide and `108 + bodyHeight` tall, the screen edge at its right side; the left
/// edge flips the view about its vertical center, as the tab was flipped. `bodyHeight` animates, so the rail grows
/// downward from a top that never moves.
struct EdgeRailShape: Shape {
    var bodyHeight: CGFloat

    var animatableData: CGFloat {
        get { bodyHeight }
        set { bodyHeight = newValue }
    }

    /// The filled silhouette, closed along the screen edge.
    func path(in rect: CGRect) -> Path {
        var path = outline(in: rect)
        path.closeSubpath()
        return path
    }

    /// The top shoulder, the inner face straight down and the bottom shoulder, left open along the screen edge.
    func outline(in rect: CGRect) -> Path {
        let body = max(0, bodyHeight)
        let top = EdgeRailMetrics.topShoulder
        let bottom = EdgeRailMetrics.bottomShoulder
        let origin = CGPoint(x: rect.minX, y: rect.minY)
        let low = CGPoint(x: rect.minX, y: rect.minY + EdgeRailMetrics.shoulder + body)
        func at(_ p: CGPoint, _ o: CGPoint) -> CGPoint { CGPoint(x: o.x + p.x, y: o.y + p.y) }
        var path = Path()
        path.move(to: at(top.from, origin))
        path.addCurve(to: at(top.to, origin), control1: at(top.control1, origin), control2: at(top.control2, origin))
        path.addLine(to: at(bottom.from, low))
        path.addCurve(to: at(bottom.to, low), control1: at(bottom.control1, low), control2: at(bottom.control2, low))
        return path
    }
}

/// The rail's hairline: `EdgeRailShape`'s curve without the closing run along the screen edge, so the stroke follows
/// the shoulders and the inner face only (rail rings design, 2026-11-13: "along the curved and outer edges").
struct EdgeRailOutline: Shape {
    var bodyHeight: CGFloat

    var animatableData: CGFloat {
        get { bodyHeight }
        set { bodyHeight = newValue }
    }

    func path(in rect: CGRect) -> Path {
        EdgeRailShape(bodyHeight: bodyHeight).outline(in: rect)
    }
}
