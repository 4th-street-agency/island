import AppKit
import SwiftUI
import IslandCore

/// The rail window on one right edge display (Edge Rail step 2, 2026-11-10): 380 wide, as tall as the visible frame,
/// flush right. At rest it draws the handle and ignores the mouse. Resting the pointer on the hot zone for 0.15 s
/// (no button down) opens the rail, moving along it names the tool under the pointer, and leaving it for 0.3 s closes
/// it; the cards come with the next task. The pointer is read from global and local move monitors, the same way
/// `MouseTracker` does for the islands. Kept by display ID by `IslandWindowManager`.
@MainActor
final class EdgeRailController {
    let displayID: CGDirectDisplayID
    let panel = IslandPanel()
    private let model: AppModel
    private let railModel: EdgeRailModel
    private var monitors: [Any] = []
    private var escapeMonitor: Any?
    private var dwellTimer: Timer?
    private var closeTimer: Timer?
    /// Set by `island://debug?rail=open` so a real pointer elsewhere does not close the rail under a capture.
    private var pinnedOpen = false
    private static let escapeKey: UInt16 = 53

    init(model: AppModel, displayID: CGDirectDisplayID) {
        self.model = model
        self.displayID = displayID
        let tools = Self.tools(for: model)
        railModel = EdgeRailModel(tools: tools, metrics: EdgeRailMetrics(height: 0, toolCount: tools.count))
        let host = FirstMouseHostingView(rootView: EdgeRailView(model: railModel))
        host.frame = NSRect(x: 0, y: 0, width: EdgeRailMetrics.width, height: 0)
        panel.contentView = host
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        startMonitors()
    }

    private func startMonitors() {
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.update() }
            return event
        }) { monitors.append(m) }
        // A click anywhere off the rail closes it at once.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.railModel.state.isOpen, !self.pinnedOpen, !self.pointerIsOverRail else { return }
                self.send(.escape)
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            guard event.keyCode == Self.escapeKey, let self, self.railModel.state.isOpen else { return event }
            MainActor.assumeIsolated { self.send(.escape) }
            return nil
        }) { monitors.append(m) }
    }

    /// Escape also closes the open rail while another app is in front, through a global monitor that exists only
    /// while the rail is open (as the island's does; it needs the same Accessibility permission).
    private func watchEscapeWhileOpen(_ open: Bool) {
        if open, escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == Self.escapeKey else { return }
                MainActor.assumeIsolated { self?.send(.escape) }
            }
        } else if !open, let monitor = escapeMonitor {
            NSEvent.removeMonitor(monitor)
            escapeMonitor = nil
        }
    }

    // MARK: Pointer

    /// The pointer in window local, top left origin points.
    private var localPointer: CGPoint {
        let p = NSEvent.mouseLocation
        return CGPoint(x: p.x - panel.frame.minX, y: panel.frame.maxY - p.y)
    }

    /// Inclusive on every edge: the pointer rests exactly on the screen's last column.
    private static func contains(_ rect: CGRect, _ p: CGPoint) -> Bool {
        p.x >= rect.minX && p.x <= rect.maxX && p.y >= rect.minY && p.y <= rect.maxY
    }

    private var bounds: CGRect { CGRect(x: 0, y: 0, width: panel.frame.width, height: panel.frame.height) }

    /// The hot zone clipped to the window: at the anchor extremes it reaches 20 pt past the top or bottom.
    private func inHotZone(_ p: CGPoint) -> Bool {
        Self.contains(railModel.metrics.hotZone.intersection(bounds), p)
    }

    /// Over the rail (widened by 10), its label or an open card: what keeps the rail open and takes the mouse.
    private func isOverRail(_ p: CGPoint) -> Bool {
        let metrics = railModel.metrics
        if Self.contains(metrics.rail.insetBy(dx: -10, dy: 0), p) { return true }
        if let tool = railModel.state.selected, let index = railModel.state.tools.firstIndex(of: tool) {
            // The label is a non-interactive pill left of the rail; about 9 pt a letter plus its padding.
            let anchor = metrics.labelCenter(for: index)
            let width = CGFloat(tool.title.count) * 9 + 16
            if Self.contains(CGRect(x: anchor.x - width, y: anchor.y - 12, width: width, height: 24), p) { return true }
            if case .card = railModel.state.phase {
                if Self.contains(metrics.card(for: index, height: railModel.cardHeight), p) { return true }
            }
        }
        return false
    }

    private var pointerIsOverRail: Bool { isOverRail(localPointer) }

    /// One pass over the pointer for every move: the dwell, the hovered tool, the close delay and the mouse switch.
    private func update() {
        let p = localPointer
        let state = railModel.state
        if !state.isOpen {
            if inHotZone(p) {
                if dwellTimer == nil {
                    dwellTimer = Timer.scheduledTimer(withTimeInterval: EdgeRailMetrics.hoverDelay, repeats: false) { [weak self] _ in
                        MainActor.assumeIsolated { self?.dwelled() }
                    }
                }
            } else {
                cancelDwell()
            }
        } else if !pinnedOpen {
            if let index = railModel.metrics.toolIndex(at: p), index < state.tools.count {
                send(.hovered(state.tools[index]))
            }
            if inHotZone(p) || isOverRail(p) {
                closeTimer?.invalidate()
                closeTimer = nil
            } else if closeTimer == nil {
                closeTimer = Timer.scheduledTimer(withTimeInterval: EdgeRailMetrics.closeDelay, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.closeDelayPassed() }
                }
            }
        }
        refreshMouse()
    }

    private func dwelled() {
        dwellTimer = nil
        guard !railModel.state.isOpen, inHotZone(localPointer) else { return }
        send(.dwelled(buttonsDown: NSEvent.pressedMouseButtons != 0))
    }

    private func closeDelayPassed() {
        closeTimer = nil
        let p = localPointer
        guard railModel.state.isOpen, !pinnedOpen, !inHotZone(p), !isOverRail(p) else { return }
        send(.left)
    }

    private func cancelDwell() {
        dwellTimer?.invalidate()
        dwellTimer = nil
    }

    /// The panel takes the mouse exactly while the pointer is over the rail, its label or an open card.
    private func refreshMouse() {
        let wantsMouse = railModel.state.isOpen && pointerIsOverRail
        if panel.ignoresMouseEvents == wantsMouse { panel.ignoresMouseEvents = !wantsMouse }
    }

    /// Every input goes through here so the timers, the Escape monitor and the mouse switch follow the phase.
    private func send(_ input: EdgeRailInput) {
        railModel.state.handle(input)
        stateChanged()
    }

    private func stateChanged() {
        let open = railModel.state.isOpen
        watchEscapeWhileOpen(open)
        if open { cancelDwell() } else {
            closeTimer?.invalidate()
            closeTimer = nil
            pinnedOpen = false
        }
        refreshMouse()
    }

    private static func tools(for model: AppModel) -> [EdgeRailTool] {
        EdgeRailTool.visible(hiddenTabs: model.machine.hiddenTabs, captureEnabled: model.enabledFeatures.contains(.capture))
    }

    /// Places the window flush right on `screen`'s visible frame and refreshes the tools and the frames.
    func reposition(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - EdgeRailMetrics.width, y: visible.minY,
                           width: EdgeRailMetrics.width, height: visible.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let tools = Self.tools(for: model)
        if railModel.state.tools != tools { railModel.state.tools = tools }
        let metrics = EdgeRailMetrics(height: visible.height, toolCount: tools.count, anchor: railModel.metrics.anchor)
        if railModel.metrics != metrics { railModel.metrics = metrics }
        stateChanged()
    }

    func applySharing() {
        let sharing: NSWindow.SharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        if panel.sharingType != sharing { panel.sharingType = sharing }
    }

    /// Opens the card for `tool`; added with the hover work.
    func open(_ tool: EdgeRailTool) {
        send(.open(tool))
    }

    /// `island://debug?rail=open[&tool=...]` opens the rail with `tool` selected (the first when nil) and holds it
    /// open against the real pointer; `rail=close` lets go. For captures without moving the pointer.
    func debugSetOpen(_ open: Bool, tool: EdgeRailTool?) {
        if open {
            send(.dwelled(buttonsDown: false))
            if let tool { send(.hovered(tool)) }
            pinnedOpen = true
        } else {
            pinnedOpen = false
            send(.left)
        }
    }

    /// Ends the window, for a display that went away or changed placement.
    func close() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        watchEscapeWhileOpen(false)
        cancelDwell()
        closeTimer?.invalidate()
        closeTimer = nil
        panel.orderOut(nil)
        panel.close()
    }
}
