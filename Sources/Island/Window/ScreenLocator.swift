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
