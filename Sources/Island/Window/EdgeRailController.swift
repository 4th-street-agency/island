import AppKit
import SwiftUI
import IslandCore

/// The rail window on one edge display (Edge Rail step 2, 2026-11-10): 380 wide, as tall as the visible frame, flush
/// with the screen edge it lives on (right, or left since Isaac 2026-11-11). At rest it draws the handle and ignores
/// the mouse everywhere but the tab itself. Resting the pointer on the hot zone for 0.15 s (no button down) opens the
/// rail, moving along it names the tool under the pointer, and leaving it for 0.3 s closes it; a click on a tool opens
/// its card. At rest the live activities and notices sit as chips above and below the tab: the window takes the mouse
/// over one, resting on it names it in a label and a click opens its card (Edge Rail step 3, 2026-11-11). A click on the tab opens the rail too, and holding the tab for 0.25 s lifts it to be dragged to either
/// edge of this screen at any height (`EdgeTabPress`, `EdgeDrop`). The pointer is read from global and local move
/// monitors, the same way `MouseTracker` does for the islands. Kept by display ID by `IslandWindowManager`.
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
    /// A mouse down landed in the open rail or card and its button may still be held: a scrub bar, the timer ruler or
    /// a held button. The card stays open and keeps the mouse until the release (stress test 2026-11-11, Isaac
    /// 2026-11-11). Read together with the button itself, so a release the window never saw cannot hold it open.
    private var cardPress = false
    /// The phase VoiceOver last heard of, so a card opening or closing is announced once.
    private var announcedPhase: EdgeRailState.Phase = .rest
    private static let escapeKey: UInt16 = 53
    /// The tab was dropped (or placed from the debug route) and the preferences written: the manager re-places the
    /// rails from them.
    var onPlaced: (() -> Void)?
    /// The press on the tab from mouse down to mouse up (rail drag, Isaac 2026-11-11).
    private var press: EdgeTabPress?
    private var liftTimer: Timer?
    /// Checks the button every 0.1 s for the length of a press, so a press whose release the system swallowed ends
    /// even when no events arrive (review of feat/rail-drag, 2026-11-11).
    private var pressWatchdog: Timer?
    /// Holds the dwell after a drop until the pointer has left the hot zone once.
    private var dwellGate = EdgeDwellGate()
    /// The session resigning and the screens sleeping end a press (they can swallow its release).
    private var systemObservers: [NSObjectProtocol] = []
    /// The floating copy of the tab while lifted, snapping or being put back.
    private var float: EdgeTabFloat?
    /// From a drop or a put back until the rail window shows its tab in place.
    private var placing = false
    private var closed = false
    /// When the rail last closed, and whether it was open at the last `stateChanged`: a chip's hover label waits for
    /// the tool label to finish collapsing (0.15 s) before it appears.
    private var railClosedAt: TimeInterval = -1
    private var wasOpen = false
    private var hoverTimer: Timer?
    /// The chip the pointer is over and when it entered, for the label's hover delay.
    private var chipEntered: (id: String, time: TimeInterval)?

    /// The edge this rail lives on and the handle's height, as placed.
    var side: EdgeSide { railModel.metrics.side }
    var anchor: CGFloat { railModel.metrics.anchor }

    init(model: AppModel, displayID: CGDirectDisplayID) {
        self.model = model
        self.displayID = displayID
        let tools = Self.currentTools
        railModel = EdgeRailModel(tools: tools, metrics: EdgeRailMetrics(height: 0, toolCount: tools.count))
        let host = FirstMouseHostingView(rootView: EdgeRailView(model: railModel, app: model))
        host.frame = NSRect(x: 0, y: 0, width: EdgeRailMetrics.width, height: 0)
        panel.contentView = host
        railModel.onToolClick = { [weak self] tool in self?.toolClicked(tool) }
        railModel.onTabActivate = { [weak self] in self?.tabActivated() }
        railModel.onChipClick = { [weak self] chip in self?.chipClicked(chip) }
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        startMonitors()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] {
            systemObservers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.abandonPress() }
            })
        }
    }

    private func startMonitors() {
        // First, so a press on the tab is taken before the other monitors see it; the drags and the release of a press
        // that began on the tab come back to this window wherever the pointer goes.
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp], handler: { [weak self] event in
            let type = event.type
            let taken = MainActor.assumeIsolated { () -> Bool in
                guard let self else { return false }
                switch type {
                case .leftMouseDown: return event.window === self.panel && self.pressBegan()
                case .leftMouseDragged:
                    guard self.press != nil else { return false }
                    self.pressMoved()
                    return true
                case .leftMouseUp:
                    guard self.press != nil else {
                        // A press that began in the card ended: the close delay may arm again.
                        if self.cardPress {
                            self.cardPress = false
                            self.update()
                        }
                        return false
                    }
                    self.pressEnded()
                    return true
                default: return false
                }
            }
            return taken ? nil : event
        }) { monitors.append(m) }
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
                guard let self else { return false }
                // During a drag Escape puts the tab back whichever of Island's windows has the keyboard: the rail is
                // closed then, so the check below would let it through (review of feat/rail-drag, 2026-11-11).
                if keyCode == Self.escapeKey, self.isDragging {
                    self.escapePressed()
                    return true
                }
                // Escape typed in another of Island's windows (Settings) belongs to that window.
                guard self.railModel.state.isOpen, event.window === self.panel else { return false }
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
                guard let self, event.window === self.panel, self.railModel.state.isOpen, self.press == nil else { return }
                self.cardPress = true
                if !self.panel.isKeyWindow { self.panel.makeKey() }
            }
            return event
        }) { monitors.append(m) }
    }

    /// The first Escape clears a Tray card's selection; the next closes the rail. During a drag it puts the tab back.
    private func escapePressed() {
        if isDragging {
            press?.cancel()
            putBack()
            return
        }
        let tray = model.tray
        if railModel.state.phase == .card(.tray), !tray.selection.isEmpty { tray.clearSelection() } else { send(.escape) }
    }

    /// A card opened without the pointer (menu bar item, hotkey, VoiceOver) or a Tray selection takes the keyboard, so
    /// Escape, Command-A and Command-C reach it and Full Keyboard Access and VoiceOver can move into it (stress test
    /// 2026-11-11). It is given back on closing, as before.
    private func takeKeyboard() {
        guard railModel.state.isOpen, !panel.isKeyWindow else { return }
        panel.makeKey()
    }

    /// What keeps an open rail or card from closing when the pointer leaves it (stress test 2026-11-11, Isaac
    /// 2026-11-11): a selection in the Tray card, as the panel's `holdsOpen` does; a press that began in the card with
    /// its button still down; text typed into a field in the card, which closing would throw away.
    private var holdsOpen: Bool {
        guard railModel.state.isOpen else { return false }
        if railModel.state.phase == .card(.tray), !model.tray.selection.isEmpty { return true }
        if cardPress, NSEvent.pressedMouseButtons & 1 != 0 { return true }
        return isTyping
    }

    /// A text field in the card has the keyboard and holds text (the Clipboard card's search). That field takes the
    /// keyboard as soon as the card does, so an empty one does not count: there is nothing to lose.
    private var isTyping: Bool {
        guard panel.isKeyWindow, let editor = panel.firstResponder as? NSTextView, editor.isFieldEditor else { return false }
        return !editor.string.isEmpty
    }

    /// The Tray selection changed. A selection in this rail's Tray card holds it open and takes the keyboard; once the
    /// selection ends with the pointer away, the close delay arms as if the pointer had just left.
    func trayHoldChanged() {
        guard railModel.state.phase == .card(.tray) else { return }
        if model.tray.selection.isEmpty {
            update()
        } else {
            closeTimer?.invalidate()
            closeTimer = nil
            takeKeyboard()
        }
    }

    /// Escape also closes the open rail while another app is in front, through a global monitor that exists only
    /// while the rail is open (as the island's does; it needs the same Accessibility permission), or while the tab is
    /// dragged, to put it back (Isaac 2026-11-11).
    private func updateEscapeWatch() {
        let wanted = !closed && (railModel.state.isOpen || isDragging)
        if wanted, escapeMonitor == nil {
            escapeMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == Self.escapeKey else { return }
                MainActor.assumeIsolated {
                    guard let self, !self.panel.isKeyWindow else { return }
                    self.escapePressed()
                }
            }
        } else if !wanted, let monitor = escapeMonitor {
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
        // No label while a card is open: the card is the only thing beside the rail then.
        if case .card = railModel.state.phase {} else if let tool = railModel.state.selected, let index = tools.firstIndex(of: tool) {
            // The label is a non-interactive pill beside the rail, toward the screen; about 9 pt a letter plus its padding.
            let anchor = metrics.labelCenter(for: index)
            let width = CGFloat(tool.title.count) * 9 + 16
            let x = metrics.side == .left ? anchor.x : anchor.x - width
            if Self.contains(CGRect(x: x, y: anchor.y - 12, width: width, height: 24), p) { return true }
        }
        // The card belongs to the tool that opened it, not to the one hovered on the way to it.
        if case .card(let cardTool) = railModel.state.phase, let index = tools.firstIndex(of: cardTool),
           Self.contains(metrics.card(for: index, height: railModel.cardHeight), p) { return true }
        return false
    }

    private var pointerIsOverRail: Bool { isOverRail(localPointer) }

    /// One pass over the pointer for every move: the dwell, the hovered tool, the close delay and the mouse switch.
    private func update() {
        // A press whose release was lost ends here (and has refreshed the mouse).
        if press != nil, releaseWasLost() { return }
        // A press on the tab, and a tab snapping into place, have the pointer to themselves.
        guard press == nil, !placing else {
            refreshMouse()
            return
        }
        guard !railModel.hidden else {
            cancelDwell()
            refreshMouse()
            return
        }
        let p = localPointer
        let state = railModel.state
        if !state.isOpen {
            // After a drop the dwell waits for the pointer to leave the hot zone once (`EdgeDwellGate`). Resting on a chip
            // never starts it (a chip sits clear of the hot zone, but the rule is stated).
            if dwellGate.pointer(inHotZone: inHotZone(p)), chip(at: p) == nil {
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
            if inHotZone(p) || isOverRail(p) || holdsOpen {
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
        guard !railModel.hidden, !railModel.state.isOpen, press == nil, !placing, inHotZone(p), chip(at: p) == nil else { return }
        send(.dwelled(buttonsDown: NSEvent.pressedMouseButtons != 0))
        openedAtPointer(p)
    }

    /// The rail just opened under the pointer (a dwell or a click on the tab): the pointer is there already, and the
    /// row nearest it is selected.
    private func openedAtPointer(_ p: CGPoint) {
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
        guard railModel.state.isOpen, enteredSinceOpen, !inHotZone(p), !isOverRail(p), !holdsOpen else { return }
        send(.left)
    }

    private func cancelDwell() {
        dwellTimer?.invalidate()
        dwellTimer = nil
    }

    /// The chip under a window local point, if one is drawn: the rail is at rest, the tab is in place and Island is
    /// shown. The same frames the chip layer draws (`EdgeRailMetrics.chipFrames`), inclusive on every edge.
    private func chip(at p: CGPoint) -> EdgeChip? {
        guard !railModel.hidden, !placing, !railModel.tabHidden, !railModel.state.isOpen else { return nil }
        let lists = railModel.chipStore.lists
        let frames = railModel.metrics.chipFrames(above: lists.above.map(\.isNotice), below: lists.below.map(\.isNotice))
        let shown = Array(zip(lists.above, frames.above)) + Array(zip(lists.below, frames.below))
        return shown.first { Self.contains($0.1, p) }?.0
    }

    /// The panel takes the mouse while the pointer is over the rail, its label or an open card, over a chip at rest
    /// (Edge Rail step 3, 2026-11-11), over the tab itself (rail drag, Isaac 2026-11-11), and for the whole of a press
    /// that began on the tab. It also keeps the hovered chip, whose text the label shows.
    private func refreshMouse() {
        let p = localPointer
        // A press on the tab has the pointer to itself: no chip is hovered while it lasts.
        let overChip = press == nil ? chip(at: p) : nil
        // The label waits the hover delay from the pointer entering the chip, and 0.15 s after the rail closed; then a
        // refresh shows it. Only the label waits: a click on the chip meanwhile still works.
        if chipEntered?.id != overChip?.id { chipEntered = overChip.map { ($0.id, now) } }
        let wait = max(EdgeRailMetrics.hoverDelay - (now - (chipEntered?.time ?? now)), 0.15 - (now - railClosedAt))
        var hovered = overChip?.id
        if overChip != nil, wait > 0 {
            hovered = nil
            if hoverTimer == nil {
                hoverTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.hoverTimer = nil
                        self?.refreshMouse()
                    }
                }
            }
        }
        if railModel.chipStore.hoveredID != hovered { railModel.chipStore.hoveredID = hovered }
        let onTab = !railModel.hidden && !placing && Self.contains(railModel.metrics.handleBounds, p)
        // A press that began in the card keeps the mouse until its release, wherever the pointer goes.
        let cardHeld = railModel.state.isOpen && cardPress && NSEvent.pressedMouseButtons & 1 != 0
        let wantsMouse = press != nil || onTab || overChip != nil || cardHeld || (railModel.state.isOpen && isOverRail(p))
        if panel.ignoresMouseEvents == wantsMouse { panel.ignoresMouseEvents = !wantsMouse }
    }

    /// Every input goes through here so the timers, the Escape monitor and the mouse switch follow the phase.
    private func send(_ input: EdgeRailInput) {
        railModel.state.handle(input)
        stateChanged()
    }

    /// A click on a tool icon: its card opens beside the rail; Capture has no page, so the rail closes and the capture
    /// menu hangs beside the Capture icon, toward the screen, on this display (final review 2026-11-10; it dropped from
    /// the active top island, which in a mixed setup is on the other display; right of the rail on the left edge, Isaac
    /// 2026-11-11). Settings closes the rail and opens Settings, as the panel header's gear does.
    private func toolClicked(_ tool: EdgeRailTool) {
        // A closed or closing rail takes no clicks (fix round 1, 2026-11-11).
        guard railModel.state.isOpen else { return }
        switch tool {
        case .capture:
            let anchor = menuAnchor(for: tool)
            let hangsRight = side == .left
            send(.escape)
            DispatchQueue.main.async { [model] in model.capture.showMenu(hangingLeftOf: anchor, hangsRight: hangsRight) }
        case .settings:
            send(.escape)
            NotificationCenter.default.post(name: .islandOpenSettings, object: nil)
        default:
            send(.clicked(tool))
        }
    }

    /// A click on a chip, or its accessibility action: an agent waiting jumps to its app as a click on its pill in the
    /// island does (`AppModel.send(.click)`), falling back to the Agents card; any other chip opens its tool's card
    /// through `open(_:)`, so the rail waits for the pointer as it does for the menu bar item. A chip whose kind has
    /// no card does nothing.
    private func chipClicked(_ chip: EdgeChip) {
        guard !railModel.hidden, !railModel.state.isOpen, press == nil, !placing else { return }
        if chip.kind == .agentWaiting, model.agents.focus(activityID: chip.id) { return }
        guard let tool = chip.tool, railModel.state.tools.contains(tool) else { return }
        open(tool)
    }

    /// The corner a menu beside `tool`'s icon hangs from, in AppKit screen points, level with the top of the tool's
    /// row: its top right corner 8 left of the rail, or on the left edge its top left corner 8 right of it. Nil when
    /// the tool is not on the rail.
    private func menuAnchor(for tool: EdgeRailTool) -> NSPoint? {
        guard let index = railModel.state.tools.firstIndex(of: tool) else { return nil }
        let metrics = railModel.metrics
        let row = metrics.toolFrame(index)
        let x = metrics.side == .left ? metrics.rail.maxX + 8 : metrics.rail.minX - 8
        return NSPoint(x: panel.frame.minX + x, y: panel.frame.maxY - row.minY)
    }

    private func stateChanged() {
        if case .card(let tool) = railModel.state.phase {
            let height = EdgeRailCard.height(for: tool)
            if railModel.cardHeight != height { railModel.cardHeight = height }
        }
        model.setRailShowsMedia(railModel.state.phase == .card(.media), on: displayID)
        // The Tray card's selection and open stacks last only while it is open, as the panel's do on its Tray tab.
        model.setRailShowsTray(railModel.state.phase == .card(.tray), on: displayID)
        let open = railModel.state.isOpen
        if wasOpen, !open { railClosedAt = now }
        wasOpen = open
        updateEscapeWatch()
        if railModel.state.phase != announcedPhase {
            announcedPhase = railModel.state.phase
            if let view = panel.contentView { NSAccessibility.post(element: view, notification: .layoutChanged) }
        }
        if open { cancelDwell() } else {
            closeTimer?.invalidate()
            closeTimer = nil
            enteredSinceOpen = false
            cardPress = false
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

    /// The window on `screen` for `side`: flush with the screen's own edge, so a Dock kept on that side never pushes
    /// the rail (and its 6 pt hot zone) off the edge, and as tall as the visible frame (stress test of main,
    /// 2026-11-11: the visible frame is for the vertical range only).
    private static func frame(on screen: NSScreen, side: EdgeSide) -> NSRect {
        let visible = screen.visibleFrame
        let x = side == .left ? screen.frame.minX : screen.frame.maxX - EdgeRailMetrics.width
        return NSRect(x: x, y: visible.minY, width: EdgeRailMetrics.width, height: visible.height)
    }

    /// A window local, top left origin rect in AppKit screen points, for a window at `window`.
    private static func screenRect(_ local: CGRect, in window: NSRect) -> CGRect {
        CGRect(x: window.minX + local.minX, y: window.maxY - local.maxY, width: local.width, height: local.height)
    }

    private var screen: NSScreen? { NSScreen.screens.first { $0.displayID == displayID } }

    /// Places the window on the edge `screen`'s placement names, at its stored height, and refreshes the tools and
    /// the frames.
    func reposition(on screen: NSScreen) {
        let side = screen.placement.edgeSide ?? .right
        // An open rail does not jump across the screen with its card: it closes first.
        if side != railModel.metrics.side, railModel.state.isOpen { send(.escape) }
        let frame = Self.frame(on: screen, side: side)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let tools = Self.currentTools
        if railModel.state.tools != tools { railModel.state.tools = tools }
        let metrics = EdgeRailMetrics(height: frame.height, toolCount: tools.count, anchor: screen.edgeAnchor, side: side)
        if railModel.metrics != metrics { railModel.metrics = metrics }
        stateChanged()
        hiddenChanged()
    }

    /// Whether this rail's display has a native Dynamic Island: built in, with a camera gap under the limit. The rail
    /// drops what that island already shows (Isaac 2026-11-10).
    private var hasNativeIsland: Bool {
        guard let screen, screen.isBuiltIn, let gap = screen.cameraGap else { return false }
        return gap < IslandPlacement.nativeIslandGapLimit
    }

    /// Rebuilds the chips from the model's activities for this display (Edge Rail step 3, 2026-11-11); publishes only
    /// when they differ, so a refresh that changes nothing redraws nothing.
    func refreshChips() {
        let source = model.chipSource
        let made = EdgeChips.make(primary: source.primary, ranked: source.ranked, nativeIsland: hasNativeIsland)
        let lists = EdgeChipLists(above: made.above, below: made.below)
        if railModel.chipStore.lists != lists { railModel.chipStore.lists = lists }
        // A chip under a resting pointer appears or goes without the pointer moving.
        refreshMouse()
    }

    /// Hide Island in the menu bar item hides the rail as it does the island (final review 2026-11-10): the handle fades,
    /// an open rail or card closes and nothing opens until it shows again. "Hide in full screen apps" does the same on
    /// a display showing a full screen app, now that the full screen watcher covers rail displays (stress test
    /// 2026-11-11).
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

    /// Opens the card for `tool`. Opened from elsewhere (not by the pointer), it stays until the pointer has come and
    /// gone, and a close delay already running stops, so it cannot close the card it just opened. An explicit open (a
    /// menu, a hotkey, a click on the island) takes the keyboard as the island's panel does, so Escape works without
    /// the Accessibility permission (stress test 2026-11-11). The debug route passes false, so a check never takes
    /// the keyboard from the app in front.
    func open(_ tool: EdgeRailTool, takesKeyboard: Bool = true) {
        guard !railModel.hidden else { return }
        send(.open(tool))
        guard railModel.state.phase == .card(tool) else { return }
        closeTimer?.invalidate()
        closeTimer = nil
        enteredSinceOpen = pointerIsOverRail
        if takesKeyboard { takeKeyboard() }
    }

    /// The panel was asked to open with no top island to show it (Right edge on every chosen display): the card of the
    /// tool for `tab` opens instead, Now Playing when `tab` has no tool on this rail. `explicit` as for the island: a
    /// click, a swipe down (the menu bar item, a hotkey, a debug URL) or a click on a child circle.
    func openForPanel(tab: PanelTab, explicit: Bool) {
        let tools = railModel.state.tools
        guard let tool = EdgeRailTool.allCases.first(where: { $0.tab == tab && tools.contains($0) })
            ?? (tools.contains(.media) ? .media : tools.first(where: { $0.tab != nil })) else { return }
        open(tool, takesKeyboard: explicit)
    }

    /// Something asked the island to fold away (the Tray's AirDrop, before the share picker shows): an open rail or
    /// card closes too (stress test 2026-11-11).
    func collapse() {
        if railModel.state.isOpen { send(.escape) }
    }

    /// The tab's accessibility action (VoiceOver, Voice Control, Switch Control): the rail opens on its first tool and
    /// takes the keyboard so focus can move into it, and closes on Escape or a click elsewhere (stress test
    /// 2026-11-11).
    private func tabActivated() {
        guard !railModel.hidden, !railModel.state.isOpen, press == nil, !placing else { return }
        send(.tabClicked(nearest: nil))
        enteredSinceOpen = false
        takeKeyboard()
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

    // MARK: Dragging the tab (Isaac 2026-11-11)

    private var isDragging: Bool { press?.phase == .lifted && !placing }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// A mouse down in this window: a press on the tab begins (true), anything else is left alone (false). A dwell
    /// timer still pending is stopped here, so the rail cannot open under the press (controller ruling, 2026-11-11).
    /// The press keeps where on the tab it was grabbed, and a watchdog runs until it ends.
    private func pressBegan() -> Bool {
        guard press == nil, !placing, !railModel.hidden,
              Self.contains(railModel.metrics.handleBounds, localPointer) else { return false }
        cancelDwell()
        let tab = Self.screenRect(railModel.metrics.handleBounds, in: panel.frame)
        press = EdgeTabPress(at: NSEvent.mouseLocation, time: now, tabCenter: CGPoint(x: tab.midX, y: tab.midY))
        let lift = Timer(timeInterval: EdgeTabPress.liftDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.pressTick() }
        }
        RunLoop.main.add(lift, forMode: .common)
        liftTimer = lift
        let watchdog = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.releaseWasLost() }
        }
        RunLoop.main.add(watchdog, forMode: .common)
        pressWatchdog = watchdog
        refreshMouse()
        return true
    }

    /// Reads the button for the press. True when the release was lost (the button has read up for
    /// `EdgeTabPress.lostReleaseGrace` with no mouse up arriving): the press has then been abandoned here.
    private func releaseWasLost() -> Bool {
        guard var next = press else { return false }
        let lost = next.button(isDown: NSEvent.pressedMouseButtons & 1 != 0, time: now)
        press = next
        if lost { abandonPress() }
        return lost
    }

    /// Ends a press that will get no release (lost, the session resigned, the screens slept): a lifted tab goes back
    /// where it was, and nothing else happens. The window stops taking the mouse beyond the tab.
    private func abandonPress() {
        guard let ended = press else { return }
        endPress()
        if ended.phase == .lifted, !placing { putBack() }
        updateEscapeWatch()
        refreshMouse()
    }

    /// The press is over: it and its timers go.
    private func endPress() {
        press = nil
        liftTimer?.invalidate()
        liftTimer = nil
        pressWatchdog?.invalidate()
        pressWatchdog = nil
    }

    private func pressTick() {
        liftTimer = nil
        guard !releaseWasLost(), var next = press else { return }
        next.held(time: now)
        apply(next)
    }

    /// Takes the press's new phase: lifts on the turn it becomes lifted, and stops the lift timer once it is decided.
    private func apply(_ next: EdgeTabPress) {
        let wasLifted = press?.phase == .lifted
        press = next
        if next.phase != .pressing {
            liftTimer?.invalidate()
            liftTimer = nil
        }
        if next.phase == .lifted, !wasLifted { lift() }
    }

    private func pressMoved() {
        guard !releaseWasLost(), var next = press else { return }
        next.moved(to: NSEvent.mouseLocation, time: now)
        apply(next)
        guard isDragging, let screen, let float, let press else { return }
        let center = press.tabCenter(for: NSEvent.mouseLocation)
        let landing = dropPoint(center, on: screen)
        float.follow(floatPoint(center, on: screen),
                     side: EdgeDrop.side(pointerX: landing.x, screenMinX: screen.frame.minX, screenMaxX: screen.frame.maxX))
    }

    private func pressEnded() {
        guard var next = press else { return }
        let pointer = NSEvent.mouseLocation
        let outcome = next.released(at: pointer, time: now)
        // A long hold whose timer had not ticked lifts here, so the drop has a floating tab to snap.
        apply(next)
        let center = next.tabCenter(for: pointer)
        // The button is up: the window stops taking the mouse beyond the tab while the tab snaps.
        endPress()
        switch outcome {
        case .click: clicked()
        case .drop: drop(center: center)
        case .none: break
        }
        updateEscapeWatch()
        refreshMouse()
    }

    /// A click on the tab opens the rail on the tool nearest the pointer's height, as the dwell does; a rail already
    /// open stays as it is (`EdgeRailInput.tabClicked`).
    private func clicked() {
        guard !railModel.hidden else { return }
        let wasOpen = railModel.state.isOpen
        let p = localPointer
        let metrics = railModel.metrics
        let tools = railModel.state.tools
        let nearest = (metrics.toolIndex(at: p) ?? metrics.toolIndex(nearestY: p.y)).flatMap { $0 < tools.count ? tools[$0] : nil }
        send(.tabClicked(nearest: nearest))
        // Opened under the pointer, so it is already there: the close delay arms once it leaves.
        if !wasOpen, railModel.state.isOpen { enteredSinceOpen = true }
    }

    /// Where the floating tab is drawn for a tab center: kept on this screen by its shadow's reach, so nothing of it
    /// shows on the next display (review of feat/rail-drag, 2026-11-11).
    private func floatPoint(_ center: CGPoint, on screen: NSScreen) -> CGPoint {
        EdgeDrop.clamped(center, to: screen.frame, margin: EdgeTabFloat.reach(tab: railModel.metrics.handleBounds.size))
    }

    /// Where a drop lands for a tab center: on this screen, so a pointer on another screen counts at the nearest point
    /// of its own. Not inset, so a still hold lands exactly where the tab was.
    private func dropPoint(_ center: CGPoint, on screen: NSScreen) -> CGPoint {
        EdgeDrop.clamped(center, to: screen.frame, margin: .zero)
    }

    /// The press held for 0.25 s: an open rail and any card fold away on `collapse` at that moment (the views animate
    /// the change to rest on it), the window's own tab gives way to a floating copy that lifts where it was grabbed and
    /// follows the pointer, and Escape is watched to put it back (controller ruling, 2026-11-11). Nothing opens again
    /// until the drop: the dwell is stopped while a press lasts.
    private func lift() {
        cancelDwell()
        if railModel.state.isOpen { send(.tabLifted) }
        guard let screen, let press else { return }
        startFloat().lift(to: floatPoint(press.tabCenter(for: NSEvent.mouseLocation), on: screen))
        updateEscapeWatch()
    }

    private func startFloat() -> EdgeTabFloat {
        if let float { return float }
        let tab = Self.screenRect(railModel.metrics.handleBounds, in: panel.frame)
        let float = EdgeTabFloat(tab: tab, side: side, sharing: panel.sharingType)
        self.float = float
        railModel.tabHidden = true
        return float
    }

    /// Let go: the nearer side of the screen at the tab's height, the tab's center being the pointer less where it was
    /// grabbed.
    private func drop(center: CGPoint) {
        guard let screen else {
            putBack()
            return
        }
        let point = dropPoint(center, on: screen)
        let visible = screen.visibleFrame
        place(side: EdgeDrop.side(pointerX: point.x, screenMinX: screen.frame.minX, screenMaxX: screen.frame.maxX),
              anchor: EdgeDrop.anchor(pointerY: visible.maxY - point.y, visibleMinY: 0, visibleHeight: visible.height))
    }

    /// The drop path, also for `island://debug?rail=place`: the floating tab (from the resting tab when nothing was
    /// lifted) glides to `side` at `anchor` on `peekOpen`, then this display's placement and anchor are written (no
    /// other display's, and never Top) and the manager re-places the rail; the floating tab goes once the rail window
    /// shows its own tab there. Landing where the tab already is changes nothing and writes nothing.
    func place(side: EdgeSide, anchor: CGFloat) {
        guard !placing, !closed else { return }
        guard let screen, let uuid = screen.uuidString else {
            putBack()
            return
        }
        let target = EdgeRailMetrics(height: screen.visibleFrame.height, toolCount: railModel.state.tools.count,
                                     anchor: anchor, side: side)
        if target.isSamePlace(as: railModel.metrics) {
            putBack()
            return
        }
        placing = true
        cancelDwell()
        if railModel.state.isOpen { send(.escape) }
        let tab = Self.screenRect(target.handleBounds, in: Self.frame(on: screen, side: side))
        let stored = target.anchor
        updateEscapeWatch()
        startFloat().snap(to: tab, side: side) { [weak self] in
            guard let self, !self.closed else { return }
            Prefs.set(PlacementStore.setting(IslandPlacement(edge: side), for: uuid, in: Prefs.string(.placements)), .placements)
            Prefs.set(EdgeAnchorStore.setting(stored, for: uuid, in: Prefs.string(.edgeAnchors)), .edgeAnchors)
            self.onPlaced?()
            self.finishPlacing()
        }
    }

    /// Escape during a drag, a lost release, or a drop with nowhere new to go: the tab glides back to where it was.
    private func putBack() {
        guard let float else {
            railModel.tabHidden = false
            return
        }
        placing = true
        updateEscapeWatch()
        float.snap(to: Self.screenRect(railModel.metrics.handleBounds, in: panel.frame), side: side) { [weak self] in
            guard let self, !self.closed else { return }
            self.finishPlacing()
        }
    }

    /// The rail window shows its tab again, and the floating copy goes a moment later, once the window has drawn it.
    /// The pointer that placed the tab is likely still on it, so the dwell waits for it to leave the hot zone first
    /// (review of feat/rail-drag, 2026-11-11).
    private func finishPlacing() {
        railModel.tabHidden = false
        placing = false
        dwellGate.hold()
        cancelDwell()
        // After a put back by Escape the press ends at the release still to come (`.none`).
        if let float {
            self.float = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { float.close() } }
        }
        updateEscapeWatch()
        refreshMouse()
    }

    /// Ends the window, for a display that went away or changed placement.
    func close() {
        closed = true
        endPress()
        for observer in systemObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        systemObservers = []
        float?.close()
        float = nil
        model.setRailShowsMedia(false, on: displayID)
        // A rail closed with its Tray card open (placement switched to Top, the display gone, clamshell) must not
        // keep the selection alive for good (review of feat/rail-polish, 2026-11-11).
        model.setRailShowsTray(false, on: displayID)
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        updateEscapeWatch()
        cancelDwell()
        hoverTimer?.invalidate()
        hoverTimer = nil
        closeTimer?.invalidate()
        closeTimer = nil
        panel.orderOut(nil)
        panel.close()
    }
}
