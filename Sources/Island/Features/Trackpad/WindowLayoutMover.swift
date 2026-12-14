import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import IslandCore
import os

/// Lays out the frontmost windows on the screen under the pointer for a trackpad layout tap. Needs Accessibility.
///
/// `apply` reads the pointer and the screens on main, then hands the rest to one serial background queue: the
/// CoreGraphics window list, the accessibility snapshots of each candidate's app (asked only as candidates need
/// them, each app with a 0.25 s messaging timeout, so a slow app never stalls main or the touch threads) and the
/// moves. Which windows go where is decided by `WindowLayoutPicker` and `WindowLayoutGeometry` in IslandCore.
/// Windows are never raised or focused.
@MainActor
final class WindowLayoutMover {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    private let queue = DispatchQueue(label: "Island window layouts", qos: .userInitiated)
    private var loggedNoTrust = false

    func apply(_ layout: TrackpadWindowLayout) {
        guard AXIsProcessTrusted() else {
            if !loggedNoTrust {
                loggedNoTrust = true
                Self.log.info("window layouts need Accessibility")
            }
            return
        }
        let screens = NSScreen.screens
        guard let primaryHeight = screens.first?.frame.height else { return }
        let frames = screens.map(\.frame)
        // The pointer is held still while a press is armed, so this is where it was when the press armed.
        let index = WindowLayoutGeometry.screenIndex(containing: NSEvent.mouseLocation, frames: frames)
        guard let screen = index.map({ screens[$0] }) ?? NSScreen.main else { return }
        let target = LayoutTarget(
            layout: layout,
            visibleFrame: screen.visibleFrame,
            primaryHeight: primaryHeight,
            screen: CaptureGeometry.cgRect(fromAppKit: screen.frame, primaryHeight: primaryHeight),
            screens: frames.map { CaptureGeometry.cgRect(fromAppKit: $0, primaryHeight: primaryHeight) },
            ownPID: ProcessInfo.processInfo.processIdentifier)
        queue.async { WindowLayoutMoves.run(target) }
    }
}

/// Everything the queue needs, read on main.
private struct LayoutTarget: Sendable {
    let layout: TrackpadWindowLayout
    /// AppKit space, menu bar and Dock excluded.
    let visibleFrame: CGRect
    let primaryHeight: CGFloat
    /// CG space.
    let screen: CGRect
    let screens: [CGRect]
    let ownPID: Int32
}

/// The window list and accessibility work, on the mover's queue only.
private enum WindowLayoutMoves {
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")
    private static let messagingTimeout: Float = 0.25
    private static let fullScreenAttribute = "AXFullScreen"

    static func run(_ target: LayoutTarget) {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let candidates = WindowLayoutPicker.candidates(
            info.compactMap(LayoutWindow.init(info:)), ownPID: target.ownPID,
            screen: target.screen, screens: target.screens)
        let slotCount = WindowLayoutGeometry.slots(target.layout, in: target.visibleFrame).count
        guard candidates.count >= 2 else { return }

        // Apps are asked in candidate order, and only until every slot has a window, so an app behind a full
        // layout is never asked at all. Each pass assigns the candidates seen so far, so the result is the same
        // as assigning them all at once.
        var snapshots: [Int32: [AXWindowSnapshot]] = [:]
        var elements: [Int32: [AXUIElement]] = [:]
        var assigned: [(window: LayoutWindow, axIndex: Int)] = []
        for end in candidates.indices {
            let pid = candidates[end].pid
            if snapshots[pid] == nil {
                let windows = axWindows(of: pid)
                elements[pid] = windows.map(\.element)
                snapshots[pid] = windows.map(\.snapshot)
            }
            assigned = WindowLayoutPicker.assign(Array(candidates.prefix(end + 1)), ax: snapshots, limit: slotCount)
            if assigned.count >= slotCount { break }
        }
        guard assigned.count >= 2 else { return }

        let frames = WindowLayoutGeometry.axFrames(target.layout, windowCount: assigned.count,
                                                   visibleFrame: target.visibleFrame,
                                                   primaryHeight: target.primaryHeight)
        var failed = 0
        for (pair, frame) in zip(assigned, frames) {
            guard let element = elements[pair.window.pid]?[pair.axIndex] else { continue }
            if !move(element, to: frame) { failed += 1 }
        }
        if failed > 0 {
            log.info("window layout: \(failed, privacy: .public) of \(frames.count, privacy: .public) moves refused")
        }
    }

    /// Size, then position, then size again: an app may refuse a size that does not fit where the window still is.
    /// False when any step was refused.
    private static func move(_ window: AXUIElement, to frame: CGRect) -> Bool {
        var size = frame.size
        var origin = frame.origin
        guard let sizeValue = AXValueCreate(.cgSize, &size),
              let originValue = AXValueCreate(.cgPoint, &origin) else { return false }
        let first = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        let second = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, originValue)
        let third = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        return first == .success && second == .success && third == .success
    }

    /// The app's windows in `kAXWindowsAttribute` order, each with what the picker needs. Empty when the app
    /// does not answer in time.
    private static func axWindows(of pid: Int32) -> [(element: AXUIElement, snapshot: AXWindowSnapshot)] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return [] }
        return windows.map { window in
            AXUIElementSetMessagingTimeout(window, messagingTimeout)
            let position = point(window, kAXPositionAttribute)
            let extent = size(window, kAXSizeAttribute)
            let frame = position.flatMap { origin in extent.map { CGRect(origin: origin, size: $0) } }
            let snapshot = AXWindowSnapshot(
                frame: frame ?? .zero,
                title: string(window, kAXTitleAttribute),
                standard: string(window, kAXSubroleAttribute) == kAXStandardWindowSubrole,
                // A window whose frame cannot be read cannot be matched, so it is treated as fixed.
                settable: frame != nil && settable(window, kAXPositionAttribute) && settable(window, kAXSizeAttribute),
                minimized: bool(window, kAXMinimizedAttribute),
                fullScreen: bool(window, fullScreenAttribute))
            return (window, snapshot)
        }
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> AnyObject? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    private static func string(_ element: AXUIElement, _ attribute: String) -> String? {
        copy(element, attribute) as? String
    }

    private static func bool(_ element: AXUIElement, _ attribute: String) -> Bool {
        (copy(element, attribute) as? NSNumber)?.boolValue ?? false
    }

    private static func point(_ element: AXUIElement, _ attribute: String) -> CGPoint? {
        guard let value = axValue(copy(element, attribute)) else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(value, .cgPoint, &point) ? point : nil
    }

    private static func size(_ element: AXUIElement, _ attribute: String) -> CGSize? {
        guard let value = axValue(copy(element, attribute)) else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(value, .cgSize, &size) ? size : nil
    }

    private static func axValue(_ object: AnyObject?) -> AXValue? {
        guard let object, CFGetTypeID(object) == AXValueGetTypeID() else { return nil }
        return (object as! AXValue)
    }

    private static func settable(_ element: AXUIElement, _ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        guard AXUIElementIsAttributeSettable(element, attribute as CFString, &settable) == .success else { return false }
        return settable.boolValue
    }
}
