import SwiftUI
import IslandCore

/// The rail's resting handle: a tab flush with the screen's right edge whose left end is fully rounded and whose
/// top and bottom ends slope out into the screen edge (Isaac 2026-11-10, "round out the ends of the side tab and
/// slope them").
///
/// `IslandShape` could not be reused turned on its side: its flare is a quarter circle of radius `topFlare`, clamped
/// to half the body's depth, and the handle is only 5 deep, so an 8 pt flare would come out 2.5 pt and its bottom
/// corner splice would fall back to a union. This draws the same idea directly. In `rect` (the handle widened by
/// `flare` above and below, flush right) each end is a concave quarter ellipse, `flare` along the edge by the
/// tab's depth across it, tangent to the screen edge at its tip and tangent to the left end's rounding where it
/// lands. The left corners are circles of half the depth.
struct EdgeRailHandleShape: Shape {
    var flare: CGFloat

    /// The filled silhouette, closed along the screen edge.
    func path(in rect: CGRect) -> Path {
        var path = outline(in: rect)
        path.closeSubpath()
        return path
    }

    /// The same curve left open at both tips, so a stroke follows the flares and never runs along the screen edge.
    func outline(in rect: CGRect) -> Path {
        let depth = rect.width
        let r = depth / 2
        // The cubic Bezier handle length for a quarter circle or ellipse, as a fraction of its radius.
        let k: CGFloat = 0.5523
        let top = rect.minY + flare, bottom = rect.maxY - flare
        let edge = rect.maxX, face = rect.minX
        var path = Path()
        path.move(to: CGPoint(x: edge, y: rect.minY))
        // Top slope: tangent to the edge at the tip, level with the top of the left rounding where it lands.
        path.addCurve(to: CGPoint(x: edge - r, y: top),
                      control1: CGPoint(x: edge, y: rect.minY + flare * k),
                      control2: CGPoint(x: edge - r + r * k, y: top))
        // Top-left corner.
        path.addCurve(to: CGPoint(x: face, y: top + r),
                      control1: CGPoint(x: edge - r - r * k, y: top),
                      control2: CGPoint(x: face, y: top + r - r * k))
        path.addLine(to: CGPoint(x: face, y: bottom - r))
        // Bottom-left corner.
        path.addCurve(to: CGPoint(x: edge - r, y: bottom),
                      control1: CGPoint(x: face, y: bottom - r + r * k),
                      control2: CGPoint(x: edge - r - r * k, y: bottom))
        // Bottom slope back out to the edge.
        path.addCurve(to: CGPoint(x: edge, y: rect.maxY),
                      control1: CGPoint(x: edge - r + r * k, y: bottom),
                      control2: CGPoint(x: edge, y: rect.maxY - flare * k))
        return path
    }
}

/// The handle's stroke: `EdgeRailHandleShape`'s curve without the closing edge, so the outline stops at the tips.
struct EdgeRailHandleOutline: Shape {
    var flare: CGFloat

    func path(in rect: CGRect) -> Path {
        EdgeRailHandleShape(flare: flare).outline(in: rect)
    }
}

/// The resting tab as drawn: black, with a light hairline that stops at the flare tips, so the tab never vanishes on
/// dark content, stronger with Increase Contrast (`EdgeRailInk`; stress test 2026-11-11, it was 16% white). Drawn for
/// the right edge; on the left edge it is flipped about its vertical center (Isaac 2026-11-11). The rail window and
/// the floating copy a drag moves both draw this.
struct EdgeRailTab: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        EdgeRailHandleShape(flare: EdgeRailMetrics.handleFlare)
            .fill(Color.black)
            .overlay(
                EdgeRailHandleOutline(flare: EdgeRailMetrics.handleFlare)
                    .stroke(EdgeRailInk.tabOutline(contrast), lineWidth: EdgeRailInk.tabOutlineWidth(contrast)))
    }
}
