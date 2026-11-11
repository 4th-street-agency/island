import AppKit
import IslandCore

enum ScreenLocator {
    /// The screens that get an island for a stored choice (`DisplayChoice`): "main" = the menu bar display, "builtin" =
    /// the laptop panel, "all" = every screen, otherwise a CGDirectDisplayID. Empty only while there is no screen at
    /// all (briefly, when the lid is closed and a display is unplugged).
    static func screens(for choice: String) -> [NSScreen] {
        let screens = NSScreen.screens
        let ids = DisplayChoice.islands(for: choice, screens: screens.map(\.displayInfo))
        return ids.compactMap { id in screens.first { $0.displayID == id } }
    }

    /// The display the pointer is on, if any.
    static func displayUnderPointer() -> CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }?.displayID
    }

    static func metrics(for screen: NSScreen) -> IslandMetrics {
        let menuBar = screen.frame.maxY - screen.visibleFrame.maxY
        let height = menuBar > 0 ? menuBar : max(24, screen.safeAreaInsets.top)
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let notchWidth = screen.frame.width - left.width - right.width
            return IslandMetrics(menuBarHeight: height, notch: CGSize(width: notchWidth, height: screen.safeAreaInsets.top))
        }
        return IslandMetrics(menuBarHeight: height)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }

    /// What `DisplayChoice` and the Settings picker need to know about a screen.
    var displayInfo: DisplayInfo { DisplayInfo(id: displayID, name: localizedName, isBuiltIn: isBuiltIn) }
}

extension NSScreen {
    /// The display's UUID as text, uppercased: the key of the stored placements (Edge Rail, 2026-11-10), read the
    /// way `FullScreenWatcher` reads it for the Spaces lookup.
    var uuidString: String? {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil, uuid) as String? else { return nil }
        return text.uppercased()
    }

    /// The width of the camera housing's gap in the top edge; nil unless the screen has a notch.
    var cameraGap: CGFloat? {
        guard safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return nil }
        return frame.width - left.width - right.width
    }

    /// Where this display's island lives: the stored choice, else Right edge on a laptop panel with a small camera
    /// gap and Top everywhere else.
    var placement: IslandPlacement {
        let stored = Prefs.string(.placements)
        guard let uuid = uuidString else { return .default(isBuiltIn: isBuiltIn, cameraGap: cameraGap) }
        return PlacementStore.placement(for: uuid, stored: stored, isBuiltIn: isBuiltIn, cameraGap: cameraGap)
    }

    /// Where the rail's handle sits on this display, a 0 to 1 fraction of the visible frame from its top: the height
    /// the tab was last dropped at, else the middle (rail drag, Isaac 2026-11-11).
    var edgeAnchor: CGFloat {
        guard let uuid = uuidString else { return EdgeAnchorStore.defaultAnchor }
        return EdgeAnchorStore.anchor(for: uuid, stored: Prefs.string(.edgeAnchors))
    }
}
