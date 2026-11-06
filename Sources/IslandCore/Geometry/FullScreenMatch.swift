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

    /// The window server's Space type for a full screen app (Split View included); a desktop is 0.
    public static let fullScreenSpaceType = 4
    /// The display identifier `CGSCopyManagedDisplaySpaces` gives when displays share one set of Spaces.
    public static let sharedSpacesIdentifier = "MAIN"

    /// Whether each display's current Space is a full screen app's, from `CGSCopyManagedDisplaySpaces`. Keyed by the
    /// display's UUID uppercased (`sharedSpacesIdentifier` when displays share Spaces); a display with no current
    /// Space is left out.
    public static func currentSpaces(_ displays: [[String: Any]]) -> [String: Bool] {
        var spaces: [String: Bool] = [:]
        for display in displays {
            guard let identifier = display["Display Identifier"] as? String,
                  let current = display["Current Space"] as? [String: Any],
                  let type = current["type"] as? Int else { continue }
            spaces[identifier.uppercased()] = type == fullScreenSpaceType
        }
        return spaces
    }

    /// A display is full screen when its current Space is a full screen app's (2026-11-03: with the Dock hidden, a
    /// window filling the MacBook's desktop is the size of a full screen window below the notch). Displays sharing
    /// one set of Spaces share its type too, so the size says which one the app fills. With no Space known, the
    /// size decides on its own.
    public static func isFullScreen(spaceIsFullScreen: Bool?, sharedSpaces: Bool, windowFills: Bool) -> Bool {
        guard let spaceIsFullScreen else { return windowFills }
        return spaceIsFullScreen && (!sharedSpaces || windowFills)
    }

    /// Whether the app in front is the one full screen on a display, which pauses breaks. A full screen app left on
    /// another display while you work elsewhere does not (Isaac 2026-11-03), so its window must fill the display too.
    public static func frontmostIsFullScreen(spaceIsFullScreen: Bool?, sharedSpaces: Bool, windowFills: Bool) -> Bool {
        windowFills && isFullScreen(spaceIsFullScreen: spaceIsFullScreen, sharedSpaces: sharedSpaces, windowFills: true)
    }

    private static func matches(_ a: CGSize, _ b: CGSize) -> Bool {
        abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }
}
