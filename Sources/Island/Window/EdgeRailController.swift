import AppKit
import SwiftUI
import IslandCore

/// The rail window on one right edge display (Edge Rail step 2, 2026-11-10): 380 wide, as tall as the visible frame,
/// flush right. At rest it draws the handle and ignores the mouse. Resting the pointer on the hot zone for 0.15 s
/// (no button down) opens the rail, moving along it names the tool under the pointer, and leaving it for 0.3 s closes
/// it; a click on a tool opens its card. The pointer is read from global and local move monitors, the same way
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
    /// Whether the pointer has been over the rail, its label or its card since the rail opened. A rail opened by
    /// dwelling starts entered; one opened by `open(_:)` (menu bar item, debug route) waits for the pointer, and the
    /// close delay arms only after that first entry. Reset when the rail returns to rest.
    private var enteredSinceOpen = false
    private static let escapeKey: UInt16 = 53

    init(model: AppModel, displayID: CGDirectDisplayID) {
        self.model = model
        self.displayID = displayID
        let tools = Self.currentTools
        railModel = EdgeRailModel(tools: tools, metrics: EdgeRailMetrics(height: 0, toolCount: tools.count))
        let host = FirstMouseHostingView(rootView: EdgeRailView(model: railModel, app: model))
        host.frame = NSRect(x: 0, y: 0, width: EdgeRailMetrics.width, height: 0)
        panel.contentView = host
        railModel.onToolClick = { [weak self] tool in self?.toolClicked(tool) }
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
                guard let self, self.railModel.state.isOpen, !self.pointerIsOverRail else { return }
                self.send(.escape)
            }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let keyCode = event.keyCode
            let command = event.modifierFlags.contains(.command)
            let character = event.charactersIgnoringModifiers?.lowercased()
            let handled = MainActor.assumeIsolated { () -> Bool in
                // Escape typed in another of Island's windows (Settings) belongs to that window.
                guard let self, self.railModel.state.isOpen, event.window === self.panel else { return false }
                if keyCode == Self.escapeKey {
                    self.escapePressed()
                    return true
                }
                // The Tray card takes the island panel's select all and copy (the panel's own monitor needs an expanded
                // model, which the rail route never has).
                guard command, self.railModel.state.phase == .card(.tray) else { return false }
                let tray = self.model.tray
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
        }) { monitors.append(m) }
        // A rail opened on hover is not key, so its keys went to the app behind. A click in an open card makes the
        // panel key, as a click in the island's open panel does, so Escape, Command-A and Command-C reach it.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel, self.railModel.state.isOpen, !self.panel.isKeyWindow else { return }
                self.panel.makeKey()
            }
            return event
        }) { monitors.append(m) }
    }

    /// The first Escape clears a Tray card's selection; the next closes the rail.
    private func escapePressed() {
        let tray = model.tray
        if railModel.state.phase == .card(.tray), !tray.selection.isEmpty { tray.clearSelection() } else { send(.escape) }
    }

    /// For a tray selection made in a card opened without a click (the rail route of `onWantsKeyboard`).
    func takeKeyboard() {
        guard case .card = railModel.state.phase, !panel.isKeyWindow else { return }
        panel.makeKey()
    }

    /// Escape also closes the open rail while another app is in front, through a global monitor that exists only
    /// while the rail is open (as the island's does; it needs the same Accessibility permission).
    private func watchEscapeWhileOpen(_ open: Bool) {
        if open, escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == Self.escapeKey else { return }
                MainActor.assumeIsolated {
                    guard let self, !self.panel.isKeyWindow else { return }
                    self.escapePressed()
                }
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
        let tools = railModel.state.tools
        // No label while a card is open: the card is the only thing left of the rail then.
        if case .card = railModel.state.phase {} else if let tool = railModel.state.selected, let index = tools.firstIndex(of: tool) {
            // The label is a non-interactive pill left of the rail; about 9 pt a letter plus its padding.
            let anchor = metrics.labelCenter(for: index)
            let width = CGFloat(tool.title.count) * 9 + 16
            if Self.contains(CGRect(x: anchor.x - width, y: anchor.y - 12, width: width, height: 24), p) { return true }
        }
        // The card belongs to the tool that opened it, not to the one hovered on the way to it.
        if case .card(let cardTool) = railModel.state.phase, let index = tools.firstIndex(of: cardTool),
           Self.contains(metrics.card(for: index, height: railModel.cardHeight), p) { return true }
        return false
    }

    private var pointerIsOverRail: Bool { isOverRail(localPointer) }

    /// One pass over the pointer for every move: the dwell, the hovered tool, the close delay and the mouse switch.
    private func update() {
        guard !railModel.hidden else {
            cancelDwell()
            refreshMouse()
            return
        }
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
        } else {
            if isOverRail(p) || inHotZone(p) { enteredSinceOpen = true }
            // Only a change of tool is sent: the same tool again would republish the state on every move.
            if let index = railModel.metrics.toolIndex(at: p), index < state.tools.count, state.selected != state.tools[index] {
                send(.hovered(state.tools[index]))
            }
            if inHotZone(p) || isOverRail(p) {
                closeTimer?.invalidate()
                closeTimer = nil
            } else if enteredSinceOpen, closeTimer == nil {
                closeTimer = Timer.scheduledTimer(withTimeInterval: EdgeRailMetrics.closeDelay, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.closeDelayPassed() }
                }
            }
        }
        refreshMouse()
    }

    /// Opens on the tool under the pointer, as the spec has it (final review 2026-11-10): `.dwelled` selects the first
    /// tool, and the pointer's own row is sent in the same turn, so the label appears on it without a glide (it has
    /// not settled yet). Beside the rail but off its rows, the row nearest the pointer's height.
    private func dwelled() {
        dwellTimer = nil
        let p = localPointer
        guard !railModel.hidden, !railModel.state.isOpen, inHotZone(p) else { return }
        send(.dwelled(buttonsDown: NSEvent.pressedMouseButtons != 0))
        guard railModel.state.isOpen else { return }
        // Opened by resting on the handle, so the pointer is already there.
        enteredSinceOpen = true
        let metrics = railModel.metrics
        let tools = railModel.state.tools
        if let index = metrics.toolIndex(at: p) ?? metrics.toolIndex(nearestY: p.y), index < tools.count,
           railModel.state.selected != tools[index] {
            send(.hovered(tools[index]))
        }
    }

    private func closeDelayPassed() {
        closeTimer = nil
        let p = localPointer
        guard railModel.state.isOpen, enteredSinceOpen, !inHotZone(p), !isOverRail(p) else { return }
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

    /// A click on a tool icon: its card opens beside the rail; Capture has no page, so the rail closes and the capture
    /// menu hangs left of the Capture icon, on this display (final review 2026-11-10; it dropped from the active top
    /// island, which in a mixed setup is on the other display). Settings closes the rail and opens Settings, as the
    /// panel header's gear does.
    private func toolClicked(_ tool: EdgeRailTool) {
        switch tool {
        case .capture:
            let anchor = menuAnchor(for: tool)
            send(.escape)
            DispatchQueue.main.async { [model] in model.capture.showMenu(hangingLeftOf: anchor) }
        case .settings:
            send(.escape)
            NotificationCenter.default.post(name: .islandOpenSettings, object: nil)
        default:
            send(.clicked(tool))
        }
    }

    /// The top right corner for a menu beside `tool`'s icon, in AppKit screen points: 8 left of the rail, level with
    /// the top of the tool's row. Nil when the tool is not on the rail.
    private func menuAnchor(for tool: EdgeRailTool) -> NSPoint? {
        guard let index = railModel.state.tools.firstIndex(of: tool) else { return nil }
        let metrics = railModel.metrics
        let row = metrics.toolFrame(index)
        return NSPoint(x: panel.frame.minX + metrics.rail.minX - 8, y: panel.frame.maxY - row.minY)
    }

    private func stateChanged() {
        if case .card(let tool) = railModel.state.phase {
            let height = EdgeRailCard.height(for: tool)
            if railModel.cardHeight != height { railModel.cardHeight = height }
        }
        model.setRailShowsMedia(railModel.state.phase == .card(.media), on: displayID)
        let open = railModel.state.isOpen
        watchEscapeWhileOpen(open)
        if open { cancelDwell() } else {
            closeTimer?.invalidate()
            closeTimer = nil
            enteredSinceOpen = false
            // Give the keyboard back to the app in front, as the island's panel does on closing.
            if panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
        }
        refreshMouse()
    }

    /// Read from the switches in the preferences, not from `AppModel`'s copy: the model reloads its copy on the turn
    /// after a defaults change, which can come after the manager's own sync (final review 2026-11-10).
    private static var currentTools: [EdgeRailTool] { EdgeRailTool.visible(enabled: FeatureSwitch.enabledNow) }

    /// Places the window flush right on `screen`'s visible frame and refreshes the tools and the frames.
    func reposition(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - EdgeRailMetrics.width, y: visible.minY,
                           width: EdgeRailMetrics.width, height: visible.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let tools = Self.currentTools
        if railModel.state.tools != tools { railModel.state.tools = tools }
        let metrics = EdgeRailMetrics(height: visible.height, toolCount: tools.count, anchor: railModel.metrics.anchor)
        if railModel.metrics != metrics { railModel.metrics = metrics }
        stateChanged()
        hiddenChanged()
    }

    /// Hide Island in the menu bar item hides the rail as it does the island (final review 2026-11-10): the handle fades,
    /// an open rail or card closes and nothing opens until it shows again. Full screen hiding is step 3; this reads
    /// `isHidden(on:)` so it applies here once the full screen watcher covers rail displays.
    func hiddenChanged() {
        let hidden = model.isHidden(on: displayID)
        if railModel.hidden != hidden { railModel.hidden = hidden }
        if hidden {
            cancelDwell()
            if railModel.state.isOpen { send(.escape) }
        }
        refreshMouse()
    }

    func applySharing() {
        let sharing: NSWindow.SharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        if panel.sharingType != sharing { panel.sharingType = sharing }
    }

    /// Opens the card for `tool`.
    func open(_ tool: EdgeRailTool) {
        guard !railModel.hidden else { return }
        let wasOpen = railModel.state.isOpen
        send(.open(tool))
        // Opened from elsewhere (not by the pointer): it stays until the pointer has come and gone.
        if !wasOpen { enteredSinceOpen = false }
    }

    /// The panel was asked to open with no top island to show it (Right edge on every chosen display): the card of the
    /// tool for `tab` opens instead, Now Playing when `tab` has no tool on this rail.
    func openForPanel(tab: PanelTab) {
        let tools = railModel.state.tools
        guard let tool = EdgeRailTool.allCases.first(where: { $0.tab == tab && tools.contains($0) })
            ?? (tools.contains(.media) ? .media : tools.first(where: { $0.tab != nil })) else { return }
        open(tool)
    }

    /// `island://debug?rail=open[&tool=...]` opens the rail with `tool` selected (the first when nil) and holds it
    /// open until the pointer has entered and left it (as `open(_:)` leaves a rail opened from elsewhere);
    /// `rail=close` closes it. For captures without moving the pointer.
    func debugSetOpen(_ open: Bool, tool: EdgeRailTool?) {
        if open {
            guard !railModel.hidden else { return }
            let wasOpen = railModel.state.isOpen
            send(.dwelled(buttonsDown: false))
            if let tool { send(.hovered(tool)) }
            if !wasOpen { enteredSinceOpen = false }
        } else {
            send(.left)
        }
    }

    /// Ends the window, for a display that went away or changed placement.
    func close() {
        model.setRailShowsMedia(false, on: displayID)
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
