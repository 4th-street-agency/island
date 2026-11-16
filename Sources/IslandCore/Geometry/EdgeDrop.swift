import CoreGraphics
import Foundation

/// Where a dragged rail tab lands when it is let go (rail drag, Isaac 2026-11-11: "either edge (left or right) of the
/// same screen, at any height"). Pure, so the drop rule is tested without a pointer. The height is
/// `EdgeRailMetrics.anchor(forTop:)`: the rail's top lands where the floating copy's top was (rail rings, 2026-11-13).
public enum EdgeDrop {
    /// The nearer side of the screen: left of its midline is the left edge; on the midline or right of it, the right
    /// (and the right when the pointer is not a number).
    public static func side(pointerX: CGFloat, screenMinX: CGFloat, screenMaxX: CGFloat) -> EdgeSide {
        pointerX < (screenMinX + screenMaxX) / 2 ? .left : .right
    }

    /// `point` kept `margin` inside `frame` on every side; the frame's center when it is smaller than the margins. The
    /// floating tab is kept on its own screen by its shadow's reach this way (review of feat/rail-drag, 2026-11-11).
    public static func clamped(_ point: CGPoint, to frame: CGRect, margin: CGSize) -> CGPoint {
        func clamp(_ v: CGFloat, _ lower: CGFloat, _ upper: CGFloat) -> CGFloat {
            lower > upper ? (lower + upper) / 2 : min(max(v, lower), upper)
        }
        return CGPoint(x: clamp(point.x, frame.minX + margin.width, frame.maxX - margin.width),
                       y: clamp(point.y, frame.minY + margin.height, frame.maxY - margin.height))
    }
}
