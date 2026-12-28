import AppKit
import SwiftUI
import IslandCore

/// One island window on one display (all displays, 2026-11-02: one per display, kept by `IslandWindowManager`). Its
/// views draw `scene`; the hover tracking and the drag watcher are the manager's, shared by every window.
@MainActor
final class IslandWindowController {
    let panel = IslandPanel()
    let scene: IslandScene
    private let model: AppModel
    private var scroll: ScrollGestureMonitor?
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    private var escapeMonitor: Any?

    var displayID: CGDirectDisplayID { scene.displayID }

    init(model: AppModel, scene: IslandScene) {
        self.model = model
        self.scene = scene
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model, scene: scene)
            .environment(\.islandWindow, ObjectIdentifier(panel)))
        host.frame = NSRect(origin: .zero, size: IslandMetrics.canvas)
        panel.contentView = host
        panel.onResignKey = { [weak panel, weak model] in
            if let panel { model?.agents.prompts.disarmKeys(in: panel) }
        }
        applySharing()
        panel.orderFrontRegardless()

        scroll = ScrollGestureMonitor(
            panel: panel,
            isExpanded: { [weak self] in self?.isOpenHere ?? false },
            closeAllowed: { [weak self] event in self?.swipeUpMayClose(at: event) ?? false },
            onSwipe: { [weak model] swipe in model?.handleSwipe(swipe) })
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let modified = !event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            let isRepeat = event.isARepeat
            let character = event.charactersIgnoringModifiers?.lowercased()
            let handled = MainActor.assumeIsolated { () -> Bool in
                guard let self, event.window === self.panel else { return false }
                if self.permissionCardInFront,
                   self.model.agents.prompts.keyPressed(character, modified: modified, isRepeat: isRepeat,
                                                        in: self.panel) { return true }
                guard self.model.machine.isExpanded else {
                    // Escape on the card only gives the keyboard back. It never answers.
                    guard keyCode == Self.escapeKey, self.permissionCardInFront else { return false }
                    self.releaseKeyboard()
                    return true
                }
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
        // anywhere in the open panel makes it key, so Escape, Command-A and Command-C reach it from then on. The
        // collapsed permission card takes it itself, once a click on it counts (`PermissionPrompts.cardClicked`); the card
        // appearing or being hovered never does (Isaac 2026-12-21: "build the agent approve and deny").
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel, self.isOpenHere, !self.panel.isKeyWindow else { return }
                self.panel.makeKey()
            }
            return event
        }
    }

    /// The panel is open on this window's display.
    private var isOpenHere: Bool { model.machine.isExpanded && scene.isActive }

    /// The permission prompt is what this window shows: as the island's card, or on the open panel's Agents page.
    private var permissionCardInFront: Bool {
        guard !model.isHidden(on: displayID), model.agents.prompts.queue.front != nil else { return false }
        if isOpenHere { return model.machine.selectedTab == .agents && !model.machine.hiddenTabs.contains(.agents) }
        return scene.shapeKind == .captureCard && scene.primary?.id == PermissionCard.activityID
    }

    /// Ends the window and its monitors, for a display that went away.
    func close() {
        scroll?.stop()
        for monitor in [keyMonitor, clickMonitor, escapeMonitor].compactMap({ $0 }) { NSEvent.removeMonitor(monitor) }
        keyMonitor = nil
        clickMonitor = nil
        escapeMonitor = nil
        panel.orderOut(nil)
        panel.close()
    }

    /// Escape (keyCode 53) can only reach the panel while it is key. A non-activating panel becomes key without
    /// activating Island, so the app the user was in stays frontmost. Ordering the panel out and straight back in
    /// is the reliable way for a non-activating panel to give keyboard focus back to that app on collapse.
    /// The manager sends an open only to the active window, and a close to every window.
    func expandedChanged(_ expanded: Bool, explicit: Bool) {
        watchEscapeWhileOpen(expanded)
        if expanded {
            if explicit { panel.makeKey() }
        } else {
            releaseKeyboard()
        }
    }

    /// Gives the keyboard back to the app in front, as closing the panel does.
    func releaseKeyboard() {
        model.agents.prompts.disarmKeys(in: panel)
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Called after every refresh. With another tab open, or something over the collapsed card (a volume change, a
    /// recording), Y, S and N go off until the card is clicked again. The keyboard a click on the collapsed card took goes
    /// back too, or typing would go nowhere.
    func permissionCardMayHaveGone() {
        guard !permissionCardInFront else { return }
        if isOpenHere { model.agents.prompts.disarmKeys(in: panel) } else { releaseKeyboard() }
    }

    /// The last permission prompt has gone: a keyboard taken for its card goes back, an open panel keeps its own.
    func releaseKeyboardIfCollapsed() {
        if !isOpenHere { releaseKeyboard() }
    }

    /// The permission prompt's own menu bar item was clicked. True when the open panel here shows the prompt.
    func openedFromMenuBar() -> Bool {
        guard isOpenHere, permissionCardInFront else { return false }
        takeKeyboard()
        model.agents.prompts.openedFromMenuBar(in: panel)
        return true
    }

    /// For a tray selection made in a panel opened on hover.
    func takeKeyboard() {
        if !panel.isKeyWindow { panel.makeKey() }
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
                    guard let self, self.isOpenHere, !self.panel.isKeyWindow else { return }
                    self.escapePressed()
                }
            }
        } else if !open, let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    /// Places the window at the top center of `screen` and gives its views that screen's metrics. Returns true when
    /// the style (notch or floating) changed.
    func reposition(on screen: NSScreen) -> Bool {
        var metrics = ScreenLocator.metrics(for: screen)
        // Debug simulation only (island://debug?forceNotch=on|off); real screens are never overridden.
        if let forced = model.notchOverride { metrics.notch = forced }
        let styleChanged = scene.setMetrics(metrics)
        let size = IslandMetrics.canvas
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        return styleChanged
    }

    func applySharing() {
        let sharing: NSWindow.SharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        if panel.sharingType != sharing { panel.sharingType = sharing }
    }

    /// A swipe up closes the open panel when it starts in the header strip, or anywhere that is not one of
    /// the panel's scrolling lists (Clipboard, Agents, the tray's card strip) or the Timer tab's ruler, which must
    /// scroll instead.
    private func swipeUpMayClose(at event: NSEvent) -> Bool {
        let point = event.locationInWindow
        if scene.metrics.isInPanelHeader(CGPoint(x: point.x, y: panel.frame.height - point.y)) { return true }
        var view = panel.contentView?.hitTest(point)
        while let current = view {
            if current is NSScrollView || current is ScrollCapturingView { return false }
            view = current.superview
        }
        return true
    }

    /// What a screen point is over. Outside both the island and its child circle, clicks pass through.
    func hover(at point: NSPoint) -> IslandHover {
        if islandScreenRect().contains(point) { return .island }
        if childScreenRect().contains(point) { return .child }
        return .none
    }

    /// The child circle's place in screen coordinates, with a small slack; empty when there is none.
    func childScreenRect() -> NSRect {
        guard !model.isHidden(on: displayID), scene.child != nil,
              let r = scene.metrics.childFrameInCanvas(for: scene.shapeKind) else { return .zero }
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height).insetBy(dx: -2, dy: -2)
    }

    /// The island's target shape in screen coordinates (bottom-left origin), with a small slack.
    /// In notch style the top corners flare outward beyond the shape's own frame, so the horizontal
    /// slack grows to at least the flare, keeping the hit area over the whole visible shape.
    /// Empty while the island is hidden, so the panel lets every click and hover through.
    func islandScreenRect() -> NSRect {
        guard !model.isHidden(on: displayID) else { return .zero }
        let r = scene.metrics.frameInCanvas(for: scene.shapeKind)
        let horizontalSlack = max(4, scene.metrics.corners(for: scene.shapeKind).topFlare)
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -horizontalSlack, dy: -4)
    }

    /// Where the capture menu drops from: just below the island's center.
    func menuAnchor() -> NSPoint {
        let island = scene.metrics.frameInCanvas(for: scene.shapeKind)
        return NSPoint(x: panel.frame.minX + island.midX, y: panel.frame.maxY - island.maxY - 4)
    }
}
