import CoreGraphics

/// Where windows go for a layout. Slots are computed in AppKit space (origin bottom left of the main display),
/// then converted to the top-left space the accessibility API moves windows in.
public enum WindowLayoutGeometry {
    /// The layout's slots inside `visible` (AppKit space), in fill order. Odd sizes give the smaller part to the
    /// left or bottom, so slots never overlap and always cover `visible`.
    public static func slots(_ layout: TrackpadWindowLayout, in visible: CGRect) -> [CGRect] {
        let leftWidth = (visible.width / 2).rounded(.down)
        let bottomHeight = (visible.height / 2).rounded(.down)
        let rightWidth = visible.width - leftWidth
        let topHeight = visible.height - bottomHeight
        let midX = visible.minX + leftWidth
        let midY = visible.minY + bottomHeight

        let left = CGRect(x: visible.minX, y: visible.minY, width: leftWidth, height: visible.height)
        let right = CGRect(x: midX, y: visible.minY, width: rightWidth, height: visible.height)
        let topLeft = CGRect(x: visible.minX, y: midY, width: leftWidth, height: topHeight)
        let topRight = CGRect(x: midX, y: midY, width: rightWidth, height: topHeight)
        let bottomLeft = CGRect(x: visible.minX, y: visible.minY, width: leftWidth, height: bottomHeight)
        let bottomRight = CGRect(x: midX, y: visible.minY, width: rightWidth, height: bottomHeight)

        switch layout {
        case .two: return [left, right]
        case .three: return [left, topRight, bottomRight]
        case .four: return [topLeft, topRight, bottomLeft, bottomRight]
        }
    }

    /// The frames to move windows to, in AX (top-left) space. Empty under two windows; otherwise the first
    /// `min(windowCount, slots)` slots.
    public static func axFrames(_ layout: TrackpadWindowLayout, windowCount: Int, visibleFrame: CGRect,
                                primaryHeight: CGFloat) -> [CGRect] {
        guard windowCount >= 2 else { return [] }
        return slots(layout, in: visibleFrame)
            .prefix(windowCount)
            .map { CaptureGeometry.cgRect(fromAppKit: $0, primaryHeight: primaryHeight) }
    }

    /// The screen under `point`: a half open match first, then one that only touches it at an edge, else nil.
    public static func screenIndex(containing point: CGPoint, frames: [CGRect]) -> Int? {
        if let index = frames.firstIndex(where: { $0.contains(point) }) { return index }
        return frames.firstIndex { point.x >= $0.minX && point.x <= $0.maxX && point.y >= $0.minY && point.y <= $0.maxY }
    }
}
