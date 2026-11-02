import AppKit
import IslandCore

/// One borderless window per display for choosing what to capture: above everything (screen saver level), on every
/// Space and over full screen apps, taking the keyboard while it is open.
final class CaptureOverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Opens and closes the overlay windows. Island is activated while they are open so Escape and Return reach them,
/// and the app that was in front gets the keyboard back when they close.
@MainActor
final class CaptureOverlayController {
    static let shared = CaptureOverlayController()

    private var windows: [CaptureOverlayWindow] = []
    /// The app that gets the keyboard back when the overlay closes.
    var previousApp: NSRunningApplication?
    var selectionViews: [SelectionView] = []
    private var displayObserver: NSObjectProtocol?
    /// Called when a display change cancels the overlay.
    var onDisplayChange: (() -> Void)?
    /// The open mode's completion (area or window), called once, with `.cancelled` when a display change closes the
    /// overlay (stress test item 6: in window mode nothing closed it, and the completion was never called).
    private var completion: ((Result) -> Void)?

    var isOpen: Bool { !windows.isEmpty }

    /// Closes the overlay and reports `result` to the open mode, once.
    func finish(_ result: Result) {
        let done = completion
        completion = nil
        close()
        done?(result)
    }

    /// Debug only (`island://debug?capture=overlay`): a 35% dim on every display with a label, closed by Escape or
    /// `capture=close`. Proves the windows sit above full screen apps before anything is built on them.
    func showProof() {
        open { _ in ProofView() }
    }

    func open(content: (NSScreen) -> NSView) {
        // Switching modes keeps the app to go back to; Island itself never is that app.
        let previous = previousApp ?? Self.frontmostOtherApp()
        close(restoringFocus: false)
        previousApp = previous
        for screen in NSScreen.screens {
            let window = CaptureOverlayWindow(screen: screen)
            let view = content(screen)
            view.frame = CGRect(origin: .zero, size: screen.frame.size)
            window.contentView = view
            windows.append(window)
            window.orderFrontRegardless()
        }
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isOpen else { return }
                self.finish(.cancelled)
                self.onDisplayChange?()
            }
        }
        NSApp.activate()
        let mouse = NSEvent.mouseLocation
        (windows.first { $0.frame.contains(mouse) } ?? windows.first)?.makeKeyAndOrderFront(nil)
    }

    /// The app in front, unless it is Island.
    static func frontmostOtherApp() -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        return front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
    }

    func close(restoringFocus: Bool = true) {
        guard !windows.isEmpty else { return }
        if restoringFocus { completion = nil }
        for window in windows { window.orderOut(nil) }
        windows = []
        selectionViews = []
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        displayObserver = nil
        if restoringFocus {
            previousApp?.activate()
            previousApp = nil
        }
    }
}

/// The proof's content: the dim and a label; Escape closes.
private final class ProofView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        let text = "Capture overlay. Press Escape." as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                                                         .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { CaptureOverlayController.shared.close() } else { super.keyDown(with: event) }
    }
}

extension CaptureOverlayController {
    enum Result {
        case area(CGRect, CaptureDisplay)
        case window(CGWindowID, String)
        case cancelled
    }
}

/// The overlay's content on one display: dim with a clear hole for the selection, crosshair, magnifier and size
/// label. The view is flipped, so its coordinates are the display's local points, top-left origin.
final class SelectionView: NSView {
    let display: CaptureDisplay
    /// A still of this display: drawn underneath when the screen is frozen, and the magnifier's source either way.
    var still: CGImage?
    /// What `still` covers, in local points: nil for the whole display (frozen), a square round the pointer (live).
    var stillArea: CGRect?
    let freeze: Bool
    var selection: CaptureSelection
    var pointer: CGPoint?
    var onFinish: (CaptureOverlayController.Result) -> Void = { _ in }
    /// Space before any drag: switch to Window mode (Task 9).
    var onWindowMode: () -> Void = {}

    init(display: CaptureDisplay, still: CGImage?, freeze: Bool) {
        self.display = display
        self.still = still
        self.freeze = freeze
        self.selection = CaptureSelection(bounds: display.frame)
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))
        // The crosshair and magnifier show at once, before the mouse moves.
        pointer = CaptureFeature.pointer()
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.crosshair.set() }
    /// The first click on a display whose overlay is not key still selects (final review #4).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private func global(_ event: NSEvent) -> CGPoint {
        let local = convert(event.locationInWindow, from: nil)
        return CGPoint(x: display.frame.minX + local.x, y: display.frame.minY + local.y)
    }

    override func mouseMoved(with event: NSEvent) {
        pointer = global(event)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        selection.begin(at: global(event))
        pointer = global(event)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        selection.drag(to: global(event))
        pointer = global(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if case .capture(let rect) = selection.release() {
            onFinish(.area(rect, display))
        } else {
            selection = CaptureSelection(bounds: display.frame)
            needsDisplay = true
        }
    }

    override func flagsChanged(with event: NSEvent) {
        selection.setAspectLock(event.modifierFlags.contains(.shift))
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: onFinish(.cancelled)
        case 36, 76:
            if case .capture(let rect) = selection.release() { onFinish(.area(rect, display)) }
        case 49:
            if selection.hasSelection { selection.setMoving(true) } else { onWindowMode() }
        case 123: selection.nudge(dx: -step, dy: 0)
        case 124: selection.nudge(dx: step, dy: 0)
        case 125: selection.nudge(dx: 0, dy: step)
        case 126: selection.nudge(dx: 0, dy: -step)
        default: super.keyDown(with: event)
        }
        needsDisplay = true
    }

    override func keyUp(with event: NSEvent) {
        if event.keyCode == 49 { selection.setMoving(false) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        if freeze, let still {
            // Flipped view: draw the still upright.
            context.saveGState()
            context.translateBy(x: 0, y: bounds.height)
            context.scaleBy(x: 1, y: -1)
            context.draw(still, in: bounds)
            context.restoreGState()
        }
        let hole = selection.hasSelection ? CaptureGeometry.localRect(selection.rect, on: display) : .null
        context.setFillColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        context.addRect(bounds)
        if !hole.isNull { context.addRect(hole) }
        context.fillPath(using: .evenOdd)
        if !hole.isNull {
            context.setStrokeColor(NSColor.white.withAlphaComponent(0.9).cgColor)
            context.setLineWidth(1)
            context.stroke(hole.insetBy(dx: 0.5, dy: 0.5))
            drawSizeLabel(for: hole)
        }
        if let pointer, display.frame.contains(pointer) {
            let local = CGPoint(x: pointer.x - display.frame.minX, y: pointer.y - display.frame.minY)
            if !selection.hasSelection { drawCrosshair(at: local, in: context) }
            drawMagnifier(at: local, pointer: pointer, in: context)
        }
    }

    private func drawCrosshair(at point: CGPoint, in context: CGContext) {
        context.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
        context.setLineWidth(1)
        context.move(to: CGPoint(x: 0, y: point.y.rounded() + 0.5))
        context.addLine(to: CGPoint(x: bounds.maxX, y: point.y.rounded() + 0.5))
        context.move(to: CGPoint(x: point.x.rounded() + 0.5, y: 0))
        context.addLine(to: CGPoint(x: point.x.rounded() + 0.5, y: bounds.maxY))
        context.strokePath()
    }

    private func drawSizeLabel(for hole: CGRect) {
        let text = "\(Int(hole.width.rounded())) × \(Int(hole.height.rounded()))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                                                         .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        var origin = CGPoint(x: hole.midX - size.width / 2, y: hole.maxY + 8)
        if origin.y + size.height + 8 > bounds.maxY { origin.y = hole.maxY - size.height - 12 }
        let pill = CGRect(x: origin.x - 8, y: origin.y - 3, width: size.width + 16, height: size.height + 6)
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        text.draw(at: origin, withAttributes: attributes)
    }

    /// 9x of 15 by 15 points in a 120 pt circle, the centre pixel outlined, and the position under it. Until a live
    /// still covers the pointer (it moved past the last square), the circle shows dark.
    private func drawMagnifier(at local: CGPoint, pointer: CGPoint, in context: CGContext) {
        let diameter: CGFloat = 120
        let source = CaptureGeometry.magnifierSource(around: pointer, on: display, side: 15)
        let area = stillArea ?? CGRect(origin: .zero, size: display.frame.size)
        let crop = still.flatMap { still in
            CaptureGeometry.magnifierCrop(source: source, stillArea: area, scale: CGFloat(still.width) / area.width)
                .flatMap { still.cropping(to: $0) }
        }
        guard crop != nil || !freeze else { return }
        var center = CGPoint(x: local.x + 30 + diameter / 2, y: local.y + 30 + diameter / 2)
        if center.x + diameter / 2 > bounds.maxX { center.x = local.x - 30 - diameter / 2 }
        if center.y + diameter / 2 + 24 > bounds.maxY { center.y = local.y - 30 - diameter / 2 - 24 }
        let circle = CGRect(x: center.x - diameter / 2, y: center.y - diameter / 2, width: diameter, height: diameter)
        context.saveGState()
        context.addEllipse(in: circle)
        context.clip()
        if let crop {
            context.interpolationQuality = .none
            context.translateBy(x: 0, y: circle.maxY + circle.minY)
            context.scaleBy(x: 1, y: -1)
            context.draw(crop, in: circle)
        } else {
            context.setFillColor(NSColor.black.withAlphaComponent(0.6).cgColor)
            context.fill(circle)
        }
        context.restoreGState()
        let cell = diameter / 15
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(1.5)
        context.stroke(CGRect(x: center.x - cell / 2, y: center.y - cell / 2, width: cell, height: cell))
        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(2)
        context.strokeEllipse(in: circle)
        let text = "\(Int(pointer.x)), \(Int(pointer.y))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                                                         .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: center.x - size.width / 2, y: circle.maxY + 6), withAttributes: attributes)
    }
}

extension CaptureOverlayController {
    /// Opens a `SelectionView` on every display. `stills` are keyed by display id.
    func selectArea(displays: [CaptureDisplay], stills: [UInt32: CGImage], freeze: Bool,
                    onWindowMode: @escaping () -> Void,
                    completion: @escaping (Result) -> Void) {
        var views: [SelectionView] = []
        open { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            let display = displays.first { $0.id == id }
                ?? CaptureDisplay(id: id, frame: CGDisplayBounds(id), scale: screen.backingScaleFactor)
            let view = SelectionView(display: display, still: stills[id], freeze: freeze)
            view.onFinish = { [weak self] result in self?.finish(result) }
            view.onWindowMode = onWindowMode
            views.append(view)
            return view
        }
        selectionViews = views
        self.completion = completion
    }

    /// Live mode: a fresh still of `area` (global points on the display) for the magnifier.
    func updateStill(_ still: CGImage, area: CGRect, for displayID: UInt32) {
        guard let view = selectionViews.first(where: { $0.display.id == displayID }) else { return }
        view.still = still
        view.stillArea = CaptureGeometry.localRect(area, on: view.display)
        view.needsDisplay = true
    }
}

/// Window mode: the window under the pointer tinted and outlined; a click captures it, Escape cancels.
final class WindowPickerView: NSView {
    let display: CaptureDisplay
    let windows: [CaptureWindowInfo]
    var highlighted: CaptureWindowInfo?
    var onFinish: (CaptureOverlayController.Result) -> Void = { _ in }

    init(display: CaptureDisplay, windows: [CaptureWindowInfo]) {
        self.display = display
        self.windows = windows
        super.init(frame: CGRect(origin: .zero, size: display.frame.size))
        // The window under the pointer is highlighted at once, before the mouse moves.
        highlighted = CaptureGeometry.window(at: CaptureFeature.pointer(), in: windows,
                                             excludingPID: ProcessInfo.processInfo.processIdentifier)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    /// The first click on a display whose overlay is not key still selects (final review #4).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseMoved(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: display.frame.minX + local.x, y: display.frame.minY + local.y)
        let next = CaptureGeometry.window(at: point, in: windows, excludingPID: ProcessInfo.processInfo.processIdentifier)
        if next != highlighted {
            highlighted = next
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        mouseMoved(with: event)
        if let highlighted { onFinish(.window(highlighted.id, highlighted.app)) }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onFinish(.cancelled) } else { super.keyDown(with: event) }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let highlighted, let context = NSGraphicsContext.current?.cgContext else { return }
        let rect = CaptureGeometry.localRect(highlighted.frame, on: display)
        context.setFillColor(NSColor.systemBlue.withAlphaComponent(0.25).cgColor)
        context.fill(rect)
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(2)
        context.stroke(rect.insetBy(dx: 1, dy: 1))
    }
}

extension CaptureOverlayController {
    /// The on-screen windows, front to back.
    static func onScreenWindows() -> [CaptureWindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { info in
            guard let id = info[kCGWindowNumber as String] as? UInt32,
                  let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
                  let layer = info[kCGWindowLayer as String] as? Int,
                  let pid = info[kCGWindowOwnerPID as String] as? Int32 else { return nil }
            let frame = CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0, width: bounds["Width"] ?? 0,
                               height: bounds["Height"] ?? 0)
            return CaptureWindowInfo(id: id, frame: frame, app: info[kCGWindowOwnerName as String] as? String ?? "",
                                     layer: layer, ownerPID: pid)
        }
    }

    func pickWindow(displays: [CaptureDisplay], completion: @escaping (Result) -> Void) {
        let windows = Self.onScreenWindows()
        open { screen in
            let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
            let display = displays.first { $0.id == id }
                ?? CaptureDisplay(id: id, frame: CGDisplayBounds(id), scale: screen.backingScaleFactor)
            let view = WindowPickerView(display: display, windows: windows)
            view.onFinish = { [weak self] result in self?.finish(result) }
            return view
        }
        self.completion = completion
    }
}
