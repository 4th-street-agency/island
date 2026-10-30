import AppKit
import SwiftUI
import IslandCore

@MainActor
final class IslandWindowController {
    let panel = IslandPanel()
    private let model: AppModel
    private(set) var tracker: MouseTracker?
    private var scroll: ScrollGestureMonitor?
    private var dragWatcher: DragWatcher?
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var escapeMonitor: Any?
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model))
        host.frame = NSRect(origin: .zero, size: IslandMetrics.canvas)
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()

        tracker = MouseTracker(
            panel: panel,
            hitTest: { [weak self] point in self?.hover(at: point) ?? .none },
            onHoverChange: { [weak model] hover in
                model?.pointerInside(hover == .island)
                model?.childHover(hover == .child)
            },
            onClickOutside: { [weak model] in
                guard let model else { return }
                if model.machine.isExpanded { model.send(.escape) } else { model.capture.dismissCard() }
            })
        scroll = ScrollGestureMonitor(
            panel: panel,
            isExpanded: { [weak model] in model?.machine.isExpanded ?? false },
            closeAllowed: { [weak self] event in self?.swipeUpMayClose(at: event) ?? false },
            onSwipe: { [weak model] swipe in model?.handleSwipe(swipe) })

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyPrefs() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandForceNotchChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } })
        applyPrefs()
        model.onHiddenChange = { [weak self] in self?.tracker?.update() }
        // On the next turn of the run loop: a hover change can publish to the hub, which refreshes the model again.
        model.onShapeChange = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.tracker?.update() } }
        }
        model.onExpandedChange = { [weak self] expanded, explicit in self?.expandedChanged(expanded, explicit: explicit) }
        model.capture.menuAnchor = { [weak self] in
            guard let self else { return nil }
            let island = self.model.metrics.frameInCanvas(for: self.model.shapeKind)
            return NSPoint(x: self.panel.frame.minX + island.midX, y: self.panel.frame.maxY - island.maxY - 4)
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let character = event.charactersIgnoringModifiers?.lowercased()
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, event.window === self.panel, self.model.machine.isExpanded else { return false }
                let tray = self.model.tray
                let onTray = self.model.machine.selectedTab == .tray
                if keyCode == Self.escapeKey {
                    self.escapePressed()
                    return true
                }
                guard onTray, command else { return false }
                switch character {
                case "a":
                    tray.selectAll()
                    return true
                case "c":
                    guard !tray.selection.isEmpty else { return false }
                    tray.copySelection()
                    return true
                default:
                    return false
                }
            }
            return handled ? nil : event
        }
        // A panel opened on hover is not key, so its keys went to the app behind (stress test 2026-10-30). A click
        // anywhere in the open panel makes it key, so Escape, Command-A and Command-C reach it from then on.
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel, self.model.machine.isExpanded,
                      !self.panel.isKeyWindow else { return }
                self.panel.makeKey()
            }
            return event
        }
        model.onWantsKeyboard = { [weak self] in
            guard let self, !self.panel.isKeyWindow else { return }
            self.panel.makeKey()
        }
        dragWatcher = DragWatcher(
            onChange: { [weak self] dragging in
                guard let self else { return }
                self.model.send(dragging ? .dragStarted : .dragEnded)
                // The pointer may have left while dragging; close if it did.
                if !dragging, self.tracker?.isInside != true { self.model.send(.pointerExited) }
            },
            onTick: { [weak self] in self?.tracker?.update() },
            ignores: { [weak model] in (model?.capture.isDraggingCard ?? false) || (model?.tray.isDraggingOut ?? false) })
        model.capture.pointerIsOverIsland = { [weak self] in self?.hover(at: NSEvent.mouseLocation) == .island }
    }

    /// Escape (keyCode 53) can only reach the panel while it is key. A non-activating panel becomes key without
    /// activating Island, so the app the user was in stays frontmost. Ordering the panel out and straight back in
    /// is the reliable way for a non-activating panel to give keyboard focus back to that app on collapse.
    private func expandedChanged(_ expanded: Bool, explicit: Bool) {
        // A click on the child opens the panel under a pointer that has not moved: it is over the panel now.
        tracker?.update()
        watchEscapeWhileOpen(expanded)
        if expanded {
            if explicit { panel.makeKey() }
        } else if panel.isKeyWindow {
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private static let escapeKey: UInt16 = 53

    /// The first Escape clears a tray selection; the next closes the panel.
    private func escapePressed() {
        let tray = model.tray
        if model.machine.selectedTab == .tray, !tray.selection.isEmpty { tray.clearSelection() } else { model.send(.escape) }
    }

    /// While the panel is open and not key (opened on hover, nothing clicked yet), Escape still closes it, through a
    /// global monitor that exists only while the panel is open. It sees the key without taking it from the app in
    /// front, and needs the Accessibility permission (the one the volume HUD asks for); without it, it never fires.
    private func watchEscapeWhileOpen(_ open: Bool) {
        if open, escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == Self.escapeKey else { return }
                MainActor.assumeIsolated {
                    guard let self, self.model.machine.isExpanded, !self.panel.isKeyWindow else { return }
                    self.escapePressed()
                }
            }
        } else if !open, let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    func reposition() {
        // With no screen at all, keep the last position; the next screen change repositions.
        guard let screen = ScreenLocator.screen(for: Prefs.string(.display)) else { return }
        var metrics = ScreenLocator.metrics(for: screen)
        // Debug simulation only (island://debug?forceNotch=on|off); real screens are never overridden.
        if let forced = model.notchOverride { metrics.notch = forced }
        model.updateMetrics(metrics)
        let size = IslandMetrics.canvas
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func applyPrefs() {
        panel.sharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        reposition()
    }

    /// A swipe up closes the open panel when it starts in the header strip, or anywhere that is not one of
    /// the panel's scrolling lists (Clipboard, Agents, the tray's card strip) or the Timer tab's ruler, which must
    /// scroll instead.
    private func swipeUpMayClose(at event: NSEvent) -> Bool {
        let point = event.locationInWindow
        if model.metrics.isInPanelHeader(CGPoint(x: point.x, y: panel.frame.height - point.y)) { return true }
        var view = panel.contentView?.hitTest(point)
        while let current = view {
            if current is NSScrollView || current is ScrollCapturingView { return false }
            view = current.superview
        }
        return true
    }

    /// What a screen point is over. Outside both the island and its child circle, clicks pass through.
    private func hover(at point: NSPoint) -> IslandHover {
        if islandScreenRect().contains(point) { return .island }
        if childScreenRect().contains(point) { return .child }
        return .none
    }

    /// The child circle's place in screen coordinates, with a small slack; empty when there is none.
    func childScreenRect() -> NSRect {
        guard !model.isHidden, model.child != nil, let r = model.metrics.childFrameInCanvas(for: model.shapeKind)
        else { return .zero }
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height).insetBy(dx: -2, dy: -2)
    }

    /// The island's target shape in screen coordinates (bottom-left origin), with a small slack.
    /// In notch style the top corners flare outward beyond the shape's own frame, so the horizontal
    /// slack grows to at least the flare, keeping the hit area over the whole visible shape.
    /// Empty while the island is hidden, so the panel lets every click and hover through.
    func islandScreenRect() -> NSRect {
        guard !model.isHidden else { return .zero }
        let r = model.metrics.frameInCanvas(for: model.shapeKind)
        let horizontalSlack = max(4, model.metrics.corners(for: model.shapeKind).topFlare)
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -horizontalSlack, dy: -4)
    }
}
