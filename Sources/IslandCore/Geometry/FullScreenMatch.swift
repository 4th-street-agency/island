import CoreGraphics

/// Whether a window fills a screen, which is how `FullScreenWatcher` tells an app is full screen.
public enum FullScreenMatch {
    /// Window bounds come back in whole points; a notch inset can be fractional.
    public static let tolerance: CGFloat = 1

    /// The window is the screen's size, or on a notched display the screen's size less the band beside the notch:
    /// full screen windows there sit below it (`topInset` is the screen's `safeAreaInsets.top`, 0 elsewhere).
    public static func fills(window: CGSize, screen: CGSize, topInset: CGFloat) -> Bool {
        if matches(window, screen) { return true }
        guard topInset > 0 else { return false }
        return matches(window, CGSize(width: screen.width, height: screen.height - topInset))
    }

    private static func matches(_ a: CGSize, _ b: CGSize) -> Bool {
        abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }
}
