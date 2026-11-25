import CoreGraphics

/// The menu bar band along the top of each screen, in AppKit coordinates (y up). On macOS 26 and later the menu bar
/// belongs to another process, so a press on one of Island's own menu bar items reaches Island as a press outside it;
/// the capture card's close-on-outside-press skips presses here, or a click on its item would close the card and
/// take the item away before the click lands (Isaac 2026-11-25).
public enum MenuBarStrip {
    public struct Screen: Sendable, Equatable {
        public var frame: CGRect
        public var visibleFrame: CGRect

        public init(frame: CGRect, visibleFrame: CGRect) {
            self.frame = frame
            self.visibleFrame = visibleFrame
        }
    }

    /// Whether `point` lies in the menu bar of the screen under it: between the top of the visible frame and the top of
    /// the screen, and never thinner than `minimumHeight` (a hidden menu bar leaves no gap above the visible frame).
    public static func contains(_ point: CGPoint, screens: [Screen], minimumHeight: CGFloat) -> Bool {
        // Closed on every side: AppKit reports a pointer pinned at a screen's top at exactly its maxY.
        guard let screen = screens.first(where: {
            (($0.frame.minX)...($0.frame.maxX)).contains(point.x) && (($0.frame.minY)...($0.frame.maxY)).contains(point.y)
        }) else { return false }
        let height = max(screen.frame.maxY - screen.visibleFrame.maxY, minimumHeight)
        return point.y >= screen.frame.maxY - height
    }
}
