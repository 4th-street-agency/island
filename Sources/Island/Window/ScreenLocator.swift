import AppKit
import IslandCore

enum ScreenLocator {
    /// "main" = the menu bar display, "builtin" = the laptop panel, otherwise a CGDirectDisplayID.
    /// Nil only while there is no screen at all (briefly, when the lid is closed and a display is unplugged).
    static func screen(for choice: String) -> NSScreen? {
        let screens = NSScreen.screens
        guard let fallback = screens.first ?? NSScreen.main else { return nil }
        switch choice {
        case "builtin":
            return screens.first(where: { $0.isBuiltIn }) ?? fallback
        case "main", "":
            return fallback
        default:
            if let id = UInt32(choice), let match = screens.first(where: { $0.displayID == id }) { return match }
            return fallback
        }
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
}
