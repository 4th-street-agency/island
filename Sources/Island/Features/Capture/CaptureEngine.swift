import AppKit
import ScreenCaptureKit
import IslandCore

/// Screenshots through ScreenCaptureKit. Island's own windows and the pointer are never in them.
@MainActor
enum CaptureEngine {
    struct Shot {
        let image: CGImage
        /// The capture's size in points (the card's "1440 × 900").
        let pointSize: CGSize
    }

    enum Failure: Error {
        case noDisplay, noWindow, encoding
    }

    /// Every display in CoreGraphics global points, with its backing scale.
    static func displays() -> [CaptureDisplay] {
        NSScreen.screens.compactMap { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
            else { return nil }
            return CaptureDisplay(id: id, frame: CGDisplayBounds(id), scale: screen.backingScaleFactor)
        }
    }

    static var hasPermission: Bool { CGPreflightScreenCaptureAccess() }

    /// `rect` (CoreGraphics global points on `display`), or the whole display when nil.
    static func capture(display: CaptureDisplay, rect: CGRect?, hideDesktopIcons: Bool) async throws -> Shot {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw Failure.noDisplay }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let iconLayer = Int(CGWindowLevelForKey(.desktopIconWindow))
        let excluded = content.windows.filter { window in
            window.owningApplication?.processID == ownPID
                || (hideDesktopIcons && window.owningApplication?.bundleIdentifier == "com.apple.finder"
                    && window.windowLayer == iconLayer)
        }
        let filter = SCContentFilter(display: scDisplay, excludingWindows: excluded)
        let area = rect.map { CaptureGeometry.localRect($0, on: display) }
            ?? CGRect(origin: .zero, size: display.frame.size)
        let config = SCStreamConfiguration()
        config.sourceRect = area
        config.width = Int((area.width * display.scale).rounded())
        config.height = Int((area.height * display.scale).rounded())
        config.showsCursor = false
        config.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return Shot(image: image, pointSize: area.size)
    }

    /// One window alone, with or without its shadow, on a transparent background.
    static func capture(windowID: CGWindowID, shadow: Bool) async throws -> Shot {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
        guard let window = content.windows.first(where: { $0.windowID == windowID }) else { throw Failure.noWindow }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let config = SCStreamConfiguration()
        config.width = Int((filter.contentRect.width * scale).rounded())
        config.height = Int((filter.contentRect.height * scale).rounded())
        config.showsCursor = false
        config.ignoreShadowsSingleWindow = !shadow
        config.shouldBeOpaque = false
        config.captureResolution = .best
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        return Shot(image: image, pointSize: filter.contentRect.size)
    }

    /// PNG with the right point size, so a Retina capture opens at its real size.
    static func png(_ shot: Shot) -> Data? {
        let rep = NSBitmapImageRep(cgImage: shot.image)
        rep.size = shot.pointSize
        return rep.representation(using: .png, properties: [:])
    }
}
