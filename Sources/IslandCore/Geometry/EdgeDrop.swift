import CoreGraphics
import Foundation

/// Where a dragged rail tab lands when it is let go (rail drag, Isaac 2026-11-11: "either edge (left or right) of the
/// same screen, at any height"). Pure, so the drop rule is tested without a pointer.
public enum EdgeDrop {
    /// The nearer side of the screen: left of its midline is the left edge; on the midline or right of it, the right
    /// (and the right when the pointer is not a number).
    public static func side(pointerX: CGFloat, screenMinX: CGFloat, screenMaxX: CGFloat) -> EdgeSide {
        pointerX < (screenMinX + screenMaxX) / 2 ? .left : .right
    }

    /// The pointer's height as the anchor fraction `EdgeRailMetrics` takes, top left origin: the handle's center lands
    /// under the pointer, kept 40 pt clear of the visible frame's top and bottom as `EdgeRailMetrics.anchorY` keeps it.
    /// The middle when there is no height, or when any input is not finite (stress test of main, 2026-11-11).
    public static func anchor(pointerY: CGFloat, visibleMinY: CGFloat, visibleHeight: CGFloat) -> CGFloat {
        guard visibleHeight > 0, visibleHeight.isFinite, pointerY.isFinite, visibleMinY.isFinite else {
            return EdgeAnchorStore.defaultAnchor
        }
        let lower = EdgeRailMetrics.anchorMargin
        let upper = max(lower, visibleHeight - EdgeRailMetrics.anchorMargin)
        return min(max(pointerY - visibleMinY, lower), upper) / visibleHeight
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
