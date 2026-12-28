import AppKit
import SwiftUI
import IslandCore

/// The rail window on one edge display (Edge Rail step 2, 2026-11-10; also on a Top display with a free edge, where it
/// stays hidden and opens only from a push, any display edge 2026-11-18): 380 wide, as tall as the visible frame, flush
/// with the screen edge it lives on (right, or left since Isaac 2026-11-11). At rest it draws the slim rail with its
/// rings (rail rings design, 2026-11-13), fed once a second, and ignores the mouse everywhere but the rest rail itself.
/// Resting the pointer on the rest rail for 0.15 s (no button down) opens the rail, moving along it names the tool under
/// the pointer, and leaving it for 0.3 s closes it; a click on a tool opens its card. A click on a ring opens its card,
/// a click elsewhere on the rest rail opens the rail, and holding it for 0.25 s lifts it to be dragged to either edge
/// of this screen at any height (`EdgeTabPress`, `EdgeDrop`); on the open rail the ring area still takes the press.
/// The pointer is read from global and local move monitors, the same way `MouseTracker` does for the islands. Kept by
/// display ID by `IslandWindowManager`.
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
    /// Called once each time the rail goes from closed to open, however it opened, so the manager can close the same
    /// display's top island panel (any display edge, 2026-11-18).
    var onOpened: (() -> Void)?
    /// The rail's display shows the top island (its placement has no edge side), as `reposition` last placed it. Such a
    /// rail never rests on screen and opens only from an edge push (any display edge, 2026-11-18).
    private(set) var islandOnTop = false
    /// Whether the rail is open now (a card or the open rows).
    var isOpen: Bool { railModel.state.isOpen }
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
    /// Feeds the rings once a second (`refreshRings`), in the common modes so a menu or a drag does not stop them.
    private var ringTimer: Timer?
    /// When the rail last went from open to closed, on the uptime clock, and the one shot that applies the fresh
    /// rings once that close has settled (`EdgeRailRing.holdsLayout`; final review of feat/rail-rings, 2026-11-16).
    private var closedAt: TimeInterval?
    private var settleTimer: Timer?
    private var wasOpen = false
    /// The push against a free side edge that opens the rail there (edge trigger, 2026-11-17), fed every `mouseMoved` and drag.
    private var push = EdgePush()
    /// Where the rail rests and which edges trigger, as `reposition` last placed it.
    private var restPlace: RestPlace?
    /// After a rail opened away from its rest place has closed: puts the rest rail back once the close has settled.
    private var restoreTimer: Timer?

    /// What `reposition` places the rail from: its screen, the rest window frame and anchor, and the trigger spans. A
    /// change of any of them while the rail is away (a screen plugged in, unplugged or rearranged, a new placement)
    /// closes it; a re-place that changes none of them (a defaults write) leaves it open.
    private struct RestPlace: Equatable {
        var screen: CGRect
        var window: NSRect
        var anchor: CGFloat
        var spans: [EdgeSide: [ClosedRange<CGFloat>]]
        var islandOnTop: Bool
    }

    /// The edge this rail lives on and its anchor (where the center of the full rest rail sits, as a fraction of the
    /// visible height; rail rings, 2026-11-13), as placed.
    var side: EdgeSide { railModel.metrics.side }
    var anchor: CGFloat { railModel.metrics.anchor }

    init(model: AppModel, displayID: CGDirectDisplayID) {
        self.model = model
        self.displayID = displayID
        let layout = EdgeRailLayout(visible: Self.currentTools, rings: [])
        railModel = EdgeRailModel(tools: layout.tools,
                                  metrics: EdgeRailMetrics(height: 0, layout: layout, tabbed: !Self.ringsOn))
        let host = FirstMouseHostingView(rootView: EdgeRailView(model: railModel, app: model)
            .environment(\.islandWindow, ObjectIdentifier(panel)))
        host.frame = NSRect(x: 0, y: 0, width: EdgeRailMetrics.width, height: 0)
        panel.contentView = host
        panel.onResignKey = { [weak panel, weak model] in
            if let panel { model?.agents.prompts.disarmKeys(in: panel) }
        }
        railModel.onToolClick = { [weak self] tool in self?.toolClicked(tool) }
        railModel.onTabActivate = { [weak self] in self?.tabActivated() }
        railModel.onRingActivate = { [weak self] tool in self?.ringActivated(tool) }
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
        startMonitors()
        let rings = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshRings() }
        }
        // A tenth of a second of slack lets the system batch the wakeups (final review of feat/rail-rings, 2026-11-16).
        rings.tolerance = 0.1
        RunLoop.main.add(rings, forMode: .common)
        ringTimer = rings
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
                case .leftMouseDown:
                    guard event.window === self.panel, self.pressBegan() else { return false }
                    // Taken here, so the prompts' own press monitor may never see it: it turns the keys off too.
                    self.model.agents.prompts.disarmKeys()
                    return true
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
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.update(event) }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.update(event) }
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
            let modified = !event.modifierFlags.isDisjoint(with: [.command, .option, .control])
            let isRepeat = event.isARepeat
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
                // Y, S and N answer the permission prompt on the Agents card, as on the island's own (Isaac 2026-12-22:
                // "build both with the menu bar change").
                if self.railModel.state.phase == .card(.agents),
                   self.model.agents.prompts.keyPressed(character, modified: modified, isRepeat: isRepeat,
                                                        in: self.panel) { return true }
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

    /// The permission prompt's own menu bar item was clicked. True when the Agents card is open here, which that click
    /// did: it closes a rail that already showed it.
    func openedFromMenuBar() -> Bool {
        guard railModel.state.phase == .card(.agents) else { return false }
        takeKeyboard()
        model.agents.prompts.openedFromMenuBar(in: panel)
        return true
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

    /// The hot zone (the rest rail, shoulders included) clipped to the window: the clamp keeps it inside, but on a
    /// screen too short for the open rail the rest rail can still run past the bottom.
    private func inHotZone(_ p: CGPoint) -> Bool {
        Self.contains(railModel.metrics.hotZone.intersection(bounds), p)
    }

    /// Over the rail (widened by 10), its label or an open card: what keeps the rail open and takes the mouse.
    private func isOverRail(_ p: CGPoint) -> Bool {
        let metrics = railModel.metrics
        if Self.contains(metrics.openRail.insetBy(dx: -10, dy: 0), p) { return true }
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

    /// One pass over the pointer for every move: the push against an edge, the dwell, the hovered tool, the close delay
    /// and the mouse switch. `event` is the move itself, when there is one.
    private func update(_ event: NSEvent? = nil) {
        let pushed = event.flatMap { pushedEdge($0) }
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
            // A push against a free edge opens the rail there, or in place at the tab's height (edge trigger).
            if let pushed {
                cancelDwell()
                openFromEdge(side: pushed, y: p.y)
                refreshMouse()
                return
            }
            // After a drop the dwell waits for the pointer to leave the hot zone once (`EdgeDwellGate`).
            if dwellGate.pointer(inHotZone: inHotZone(p)) {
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

    /// The side a `mouseMoved` pushed hard enough to open the rail on, from the pointer and the move's `deltaX`
    /// (`EdgePush`). Every move is fed, open or closed, so the push knows when the pointer arrives on and leaves the
    /// edge; the caller acts on it only while the rail is closed, shown, not placing and with no press. Drags are fed
    /// too, as moves with a button down, so a drag against the edge holds the push until the pointer leaves it.
    private func pushedEdge(_ event: NSEvent) -> EdgeSide? {
        guard event.type == .mouseMoved || event.type == .leftMouseDragged, let place = restPlace else { return nil }
        let side = EdgeTrigger.side(at: NSEvent.mouseLocation, frame: place.screen, spans: place.spans)
        let buttonsDown = event.type != .mouseMoved || NSEvent.pressedMouseButtons != 0
        guard push.moved(on: side, deltaX: event.deltaX, buttonsDown: buttonsDown) else { return nil }
        return side
    }

    /// Opens on the tool under the pointer, as the spec has it (final review 2026-11-10): `.dwelled` selects the first
    /// tool, and the pointer's own row is sent in the same turn, so the label appears on it without a glide (it has
    /// not settled yet). Beside the rail but off its rows, the row nearest the pointer's height.
    private func dwelled() {
        dwellTimer = nil
        let p = localPointer
        guard !railModel.hidden, !railModel.state.isOpen, press == nil, !placing, inHotZone(p) else { return }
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

    /// The panel takes the mouse while the pointer is over the rail (widened by 10), its label or an open card, over
    /// the grab area (the rest rail, or on the open rail its top shoulder and rest body; rail drag, Isaac 2026-11-11,
    /// and rail rings, 2026-11-13), and for the whole of a press that began there.
    private func refreshMouse() {
        let p = localPointer
        let onTab = !railModel.hidden && !placing
            && Self.contains(railModel.metrics.grabArea(open: railModel.state.isOpen), p)
        // A press that began in the card keeps the mouse until its release, wherever the pointer goes.
        let cardHeld = railModel.state.isOpen && cardPress && NSEvent.pressedMouseButtons & 1 != 0
        let wantsMouse = press != nil || onTab || cardHeld || (railModel.state.isOpen && isOverRail(p))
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

    /// The corner a menu beside `tool`'s icon hangs from, in AppKit screen points, level with the top of the tool's
    /// row: its top right corner 8 left of the rail, or on the left edge its top left corner 8 right of it. Nil when
    /// the tool is not on the rail.
    private func menuAnchor(for tool: EdgeRailTool) -> NSPoint? {
        guard let index = railModel.state.tools.firstIndex(of: tool) else { return nil }
        let metrics = railModel.metrics
        let row = metrics.rowFrame(index)
        let x = metrics.side == .left ? metrics.openRail.maxX + 8 : metrics.openRail.minX - 8
        return NSPoint(x: panel.frame.minX + x, y: panel.frame.maxY - row.minY)
    }

    private func stateChanged() {
        // Another card, or none: Y, S and N go off until the prompt's card is clicked again.
        if railModel.state.phase != .card(.agents) { model.agents.prompts.disarmKeys(in: panel) }
        if let height = wantedCardHeight, railModel.cardHeight != height { railModel.cardHeight = height }
        model.setRailShowsMedia(railModel.state.phase == .card(.media), on: displayID)
        // The Tray card's selection and open stacks last only while it is open, as the panel's do on its Tray tab.
        model.setRailShowsTray(railModel.state.phase == .card(.tray), on: displayID)
        let open = railModel.state.isOpen
        updateEscapeWatch()
        if railModel.state.phase != announcedPhase {
            announcedPhase = railModel.state.phase
            if let view = panel.contentView { NSAccessibility.post(element: view, notification: .layoutChanged) }
        }
        if open, !wasOpen {
            settleTimer?.invalidate()
            settleTimer = nil
            // An away rail opened again before it was put back stays where it is.
            restoreTimer?.invalidate()
            restoreTimer = nil
        }
        if !open, wasOpen { closeStarted() }
        let opened = open && !wasOpen
        wasOpen = open
        if opened { onOpened?() }
        if open { cancelDwell() } else {
            closeTimer?.invalidate()
            closeTimer = nil
            enteredSinceOpen = false
            cardPress = false
            // Give the keyboard back to the app in front, as the island's panel does on closing.
            releaseKeyboard()
            // At rest: the rings take their fresh set once the close has settled (`closeStarted`).
            refreshRings()
        }
        refreshMouse()
    }

    private var wantedCardHeight: CGFloat? {
        guard case .card(let tool) = railModel.state.phase else { return nil }
        return EdgeRailCard.height(for: tool, prompting: model.agents.prompts.queue.front != nil)
    }

    /// A permission prompt may have come or gone. With the Agents card open, the card grows to fit it above the sessions
    /// or shrinks back, and the hit area follows. Called on every activity refresh, so it does nothing otherwise.
    func promptsChanged() {
        guard let height = wantedCardHeight, railModel.cardHeight != height else { return }
        // Set plainly: the view animates it. Inside `withAnimation` the card was drawn one height behind.
        railModel.cardHeight = height
        update()
    }

    /// The last permission prompt has gone. An Agents card that has the keyboard closes, so typing goes back to the app
    /// in front; one opened by hover and never clicked stays (Isaac 2026-12-22: "build both with the menu bar change").
    func promptsEmptied() {
        if railModel.state.phase == .card(.agents), panel.isKeyWindow { send(.escape) }
    }

    /// Gives the keyboard back to the app in front, as the island's panel does on closing.
    func releaseKeyboard() {
        model.agents.prompts.disarmKeys(in: panel)
        guard panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// The rail just closed: the ring rows stay held until the close has settled (`EdgeRailMotion.closeSettled`, the
    /// tools' fade, the wait and `railClose`), then `refreshRings` checks again and applies the fresh set with the
    /// rest animation. Applied at once, a ring set that changed while open (a song paused from the Now Playing card)
    /// moved the rows while the tools were still fading and the body had not shrunk (final review of feat/rail-rings,
    /// 2026-11-16).
    private func closeStarted() {
        // Pushing on against the edge does not reopen the rail until the pointer has left the edge (`EdgePush.hold`).
        push.hold()
        if railModel.metrics.away { scheduleRestore() }
        closedAt = ProcessInfo.processInfo.systemUptime
        settleTimer?.invalidate()
        let settle = Timer(timeInterval: EdgeRailMotion.closeSettled + 0.02, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.settleTimer = nil
                self.refreshRings()
            }
        }
        RunLoop.main.add(settle, forMode: .common)
        settleTimer = settle
    }

    // MARK: Rings (rail rings design, 2026-11-13)

    /// The rings in use now: Now Playing (the demo track when nothing real plays), the next call (the debug stand-in
    /// call included, which nothing else sees) and the next break.
    private var freshRings: [EdgeRailRing] {
        // Rings off (rail tab mode, 2026-11-17): none are in use, so the layout is ringless and the rail rests as a tab.
        guard Self.ringsOn else { return [] }
        return EdgeRailRing.current(track: model.media.nowPlaying ?? model.media.demo?.nowPlaying,
                             events: model.calendar.events + model.calendar.demoEvents,
                             breaks: model.breaks.scheduler, breaksEnabled: model.breaks.isEnabled,
                             now: Date(), calendar: .autoupdatingCurrent)
    }

    /// The ring rows are held: open, pressed, being placed or a close still settling (`EdgeRailRing.holdsLayout`).
    private var ringsHeld: Bool {
        EdgeRailRing.holdsLayout(open: railModel.state.isOpen, pressed: press != nil, placing: placing,
                                 closedAt: closedAt, now: ProcessInfo.processInfo.systemUptime)
    }

    /// Feeds the rings, once a second, whenever the rail returns to rest and once a close has settled. At rest with no
    /// press, nothing being placed and the close settled, the rings are the fresh set and the rows follow them, a ring
    /// coming or going growing or shrinking the rail from the bottom. Otherwise the set is held
    /// (`EdgeRailRing.holdsLayout`, settled reading of the spec): the values keep updating, a ring gone out of use
    /// keeps its last value and a newly live one waits, so no row moves under the pointer, a card, the floating copy
    /// or a closing body. The layout is always built from `rings`, so the rows and the drawn rings are one set
    /// (controller ruling on Task 4, 2026-11-16). Nothing is published while the rail is hidden; it catches up when it
    /// shows again (final review of feat/rail-rings, 2026-11-16).
    private func refreshRings() {
        guard !closed, !railModel.hidden else { return }
        let holding = ringsHeld
        let shown = EdgeRailRing.shown(current: railModel.rings, fresh: freshRings, holding: holding)
        if railModel.rings != shown { railModel.rings = shown }
        guard !holding else { return }
        let layout = currentLayout
        if layout != railModel.metrics.layout || railModel.metrics.tabbed == Self.ringsOn { applyLayout(layout) }
    }

    /// The Show live activities on the rail switch (rail tab mode, 2026-11-17). Read from the preferences themselves, as
    /// the tools are, so a change is seen on the same turn as the notification.
    private static var ringsOn: Bool { Prefs.bool(.railRings) }

    /// The rows for the visible tools and the rings drawn now.
    private var currentLayout: EdgeRailLayout {
        EdgeRailLayout(visible: Self.currentTools, rings: Set(railModel.rings.map(\.kind.tool)))
    }

    /// Takes `layout` into the state's tools and the metrics, keeping the height, anchor and side. It carries the tab
    /// mode too, so the switch changes at rest, with the rings, and never under the pointer (rail tab mode, 2026-11-17).
    private func applyLayout(_ layout: EdgeRailLayout) {
        if railModel.state.tools != layout.tools { railModel.state.tools = layout.tools }
        var metrics = railModel.metrics
        metrics.layout = layout
        metrics.tabbed = !Self.ringsOn
        metrics.concealed = EdgeTrigger.hidesRest(islandOnTop: restPlace?.islandOnTop ?? false, tabbed: metrics.tabbed, spans: restPlace?.spans ?? [:])
        if railModel.metrics != metrics { railModel.metrics = metrics }
    }

    /// The rest rail in AppKit screen points, for `island://debug?displays=list`.
    var restRailScreenFrame: CGRect { Self.screenRect(railModel.metrics.restRail, in: panel.frame) }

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
    /// the frames. Also works out which of the screen's side edges a push opens the rail from (`EdgeTrigger`). A rail
    /// opened away from its rest place keeps its place while it is open or its close settles, unless the screens or
    /// the placement changed: then it closes at once and the rest rail comes back.
    func reposition(on screen: NSScreen) {
        // A Top display keeps its island; its rail rests on the right as the fallback and stays hidden (any display
        // edge, 2026-11-18).
        let onTop = screen.placement.edgeSide == nil
        let side = screen.placement.edgeSide ?? .right
        let frame = Self.frame(on: screen, side: side)
        let others = NSScreen.screens.filter { $0.displayID != displayID }.map(\.frame)
        let partial = EdgeTrigger.spans(frame: screen.frame, visible: screen.visibleFrame, others: others)
        // A Top display triggers only on a side no other screen touches; an edge display keeps the partial spans.
        let place = RestPlace(screen: screen.frame, window: frame, anchor: screen.edgeAnchor,
                              spans: onTop ? EdgeTrigger.wholeSides(partial, frame: screen.frame, others: others) : partial,
                              islandOnTop: onTop)
        islandOnTop = onTop
        let samePlace = place == restPlace
        restPlace = place
        if railModel.metrics.away {
            if samePlace, railModel.state.isOpen || restoreTimer != nil {
                stateChanged()
                hiddenChanged()
                return
            }
            // No close animation: the rest rail comes back in the same turn (`EdgeRailView`), so the restore the
            // close schedules is not needed.
            closeAtOnce(.escape)
            restoreTimer?.invalidate()
            restoreTimer = nil
        } else if side != railModel.metrics.side, railModel.state.isOpen {
            // An open rail does not jump across the screen with its card: it closes first.
            send(.escape)
        }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        // From the rings drawn now, held or fresh, so the rows and the rings stay one set.
        let layout = currentLayout
        if railModel.state.tools != layout.tools { railModel.state.tools = layout.tools }
        // The tab mode follows the switch at rest; while the rings are held it waits for `refreshRings`, so the rows
        // below a held ring do not move (rail tab mode, 2026-11-17).
        let tabbed = ringsHeld ? railModel.metrics.tabbed : !Self.ringsOn
        // In tab mode the tab is hidden while a free edge can be pushed (Isaac 2026-11-18).
        let metrics = EdgeRailMetrics(height: frame.height, layout: layout, anchor: screen.edgeAnchor, side: side,
                                      tabbed: tabbed, concealed: EdgeTrigger.hidesRest(islandOnTop: onTop, tabbed: tabbed, spans: place.spans))
        if railModel.metrics != metrics { railModel.metrics = metrics }
        stateChanged()
        hiddenChanged()
    }

    /// Opens the rail as a push against `side` at `y` (window local, from the visible frame's top) would: in place, as
    /// a dwell does, when that is the side the rail rests on and `y` is inside the rest hot zone; anywhere else away
    /// from its rest place (edge trigger, 2026-11-17). Away, the window moves to `side` for this opening only, and the
    /// metrics are set in one plain transaction with the first row's center at `y` (then clamped) and the rail fully
    /// past the edge, so nothing shows; on the next turn it opens and slides out of the edge. Nothing is written to the
    /// preferences. `waitsForPointer` (the debug route) holds it open until the pointer has come and gone, as
    /// `debugSetOpen` does.
    func openFromEdge(side: EdgeSide, y: CGFloat, waitsForPointer: Bool = false) {
        guard !railModel.hidden, !railModel.state.isOpen, press == nil, !placing, !closed, let screen else { return }
        cancelDwell()
        let rest = railModel.metrics
        if !rest.away, side == rest.side {
            let zone = rest.hotZone.intersection(bounds)
            if !zone.isNull, y >= zone.minY, y <= zone.maxY {
                send(.dwelled(buttonsDown: false))
                openedAt(y: y, waitsForPointer: waitsForPointer)
                return
            }
        }
        // A push while the last away rail is still settling replaces it.
        restoreTimer?.invalidate()
        restoreTimer = nil
        let frame = Self.frame(on: screen, side: side)
        var away = EdgeRailMetrics(height: frame.height, layout: rest.layout, side: side, tabbed: rest.tabbed, away: true)
        away.anchor = away.anchor(forFirstRowAt: y)
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) { railModel.metrics = away }
        // The window moves on the next turn too, once the rail it shows is the hidden one: the shape is past the
        // window's edge on either side, so the move shows nothing.
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.railModel.metrics == away, !self.railModel.hidden, !self.railModel.state.isOpen,
                      self.press == nil, !self.placing, !self.closed else {
                    // Bailing after the away metrics were set must not leave the rail away, closed and tabless.
                    if let self, self.railModel.metrics.away, !self.railModel.state.isOpen, !self.closed {
                        self.scheduleRestore()
                    }
                    return
                }
                if self.panel.frame != frame { self.panel.setFrame(frame, display: true) }
                self.send(.dwelled(buttonsDown: false))
                self.openedAt(y: y, waitsForPointer: waitsForPointer)
            }
        }
    }

    /// The rail just opened from an edge with the pointer at `y`: the row nearest it is selected, as for a dwell. The
    /// debug route's rail waits for the pointer before its close delay arms.
    private func openedAt(y: CGFloat, waitsForPointer: Bool) {
        openedAtPointer(CGPoint(x: railModel.metrics.openRail.midX, y: y))
        if waitsForPointer { enteredSinceOpen = false }
    }

    /// An away rail has started to close: once its body has slid back into the edge (`shrinkDelay` and `railClose`),
    /// or with Reduce Motion once the open rail has faded out, `reposition` puts the rest rail back on its stored side
    /// and it fades in.
    private func scheduleRestore() {
        restoreTimer?.invalidate()
        let wait = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? IslandMotion.reducedMotionDuration : EdgeRailMotion.shrinkDelay + IslandMotion.railClose.settleTime
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.restoreTimer = nil
                guard !self.closed, self.railModel.metrics.away, !self.railModel.state.isOpen, let screen = self.screen
                else { return }
                self.reposition(on: screen)
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        restoreTimer = timer
    }

    /// Hide Island in the menu bar item hides the rail as it does the island (final review 2026-11-10): the handle fades,
    /// an open rail or card closes and nothing opens until it shows again. "Hide in full screen apps" does the same on
    /// a display showing a full screen app, now that the full screen watcher covers rail displays (stress test
    /// 2026-11-11).
    func hiddenChanged() {
        let hidden = model.isHidden(on: displayID)
        let wasHidden = railModel.hidden
        if wasHidden != hidden { railModel.hidden = hidden }
        if hidden {
            cancelDwell()
            if railModel.state.isOpen { send(.escape) }
        } else if wasHidden {
            // The rings were not fed while hidden.
            refreshRings()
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

    /// Whether the open card is the one for `tab`: a second click on its menu bar item closes it (final review
    /// 2026-11-11).
    func showsCard(for tab: PanelTab) -> Bool {
        if case .card(let tool) = railModel.state.phase { return tool.tab == tab }
        return false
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

    /// A ring's VoiceOver action: its tool's card opens beside the rail, as a click on the ring will (rail rings design,
    /// 2026-11-13).
    private func ringActivated(_ tool: EdgeRailTool) {
        guard !railModel.hidden, press == nil, !placing else { return }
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

    // MARK: Dragging the tab (Isaac 2026-11-11)

    private var isDragging: Bool { press?.phase == .lifted && !placing }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// A mouse down in this window: a press in the grab area begins (true), anything else is left alone (false): at
    /// rest the whole rest rail, open its top shoulder and rest body, so a rail a hover opened can still be lifted
    /// while the tool rows below keep their own buttons (rail rings, 2026-11-13). A dwell timer still pending is
    /// stopped here, so the rail cannot open under the press (controller ruling, 2026-11-11). The press keeps where on
    /// the rest rail it was grabbed, and a watchdog runs until it ends.
    private func pressBegan() -> Bool {
        guard press == nil, !placing, !railModel.hidden,
              Self.contains(railModel.metrics.grabArea(open: railModel.state.isOpen), localPointer) else { return false }
        cancelDwell()
        let tab = Self.screenRect(railModel.metrics.restRail, in: panel.frame)
        // In tab mode the grab area is larger than the 5 by 72 tab, so the grip is the pointer pulled into the tab, and
        // the tab's center is held that far from the pointer for the whole drag. With the rings on the grab area lies
        // inside the rest rail, so the grip is the pointer and this changes nothing (rail tab mode, 2026-11-17).
        let mouse = NSEvent.mouseLocation
        let grip = CGPoint(x: min(max(mouse.x, tab.minX), tab.maxX), y: min(max(mouse.y, tab.minY), tab.maxY))
        press = EdgeTabPress(at: mouse, time: now,
                             tabCenter: CGPoint(x: tab.midX + mouse.x - grip.x, y: tab.midY + mouse.y - grip.y))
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

    /// A click on a ring opens its tool's card beside the rail, at rest or open (rail rings design, 2026-11-13). A
    /// click elsewhere on the rest rail opens the rail on the tool nearest the pointer's height, as the dwell does; a
    /// rail already open stays as it is (`EdgeRailInput.tabClicked`).
    private func clicked() {
        guard !railModel.hidden else { return }
        let wasOpen = railModel.state.isOpen
        let p = localPointer
        let metrics = railModel.metrics
        if let ring = metrics.restRingIndex(at: p), ring < metrics.layout.ringTools.count {
            send(.open(metrics.layout.ringTools[ring]))
            // Opened under the pointer, so it is already there: the close delay arms once it leaves. The press was
            // taken by the monitor, so the panel never saw it: the card takes the keyboard so Escape reaches it
            // without the global monitor (final review of feat/rail-rings, 2026-11-16).
            if railModel.state.isOpen {
                enteredSinceOpen = true
                takeKeyboard()
            }
            return
        }
        let tools = railModel.state.tools
        let nearest = (metrics.toolIndex(at: p) ?? metrics.toolIndex(nearestY: p.y)).flatMap { $0 < tools.count ? tools[$0] : nil }
        send(.tabClicked(nearest: nearest))
        // Opened under the pointer, so it is already there: the close delay arms once it leaves.
        if !wasOpen, railModel.state.isOpen { enteredSinceOpen = true }
    }

    /// Where the floating tab is drawn for a tab center: kept on this screen by its shadow's reach, so nothing of it
    /// shows on the next display (review of feat/rail-drag, 2026-11-11).
    private func floatPoint(_ center: CGPoint, on screen: NSScreen) -> CGPoint {
        EdgeDrop.clamped(center, to: screen.frame, margin: EdgeTabFloat.reach(tab: railModel.metrics.restRail.size))
    }

    /// Where a drop lands for a tab center: on this screen, so a pointer on another screen counts at the nearest point
    /// of its own. Not inset, so a still hold lands exactly where the tab was.
    private func dropPoint(_ center: CGPoint, on screen: NSScreen) -> CGPoint {
        EdgeDrop.clamped(center, to: screen.frame, margin: .zero)
    }

    /// The press held for 0.25 s: an open rail and any card close at once, with no close animation, and the window's
    /// own rail gives way in that frame to a floating copy of the rest rail that lifts where it was grabbed and follows
    /// the pointer (a hold already says "move it": controller ruling on Task 4, 2026-11-16, after the ruling of
    /// 2026-11-11), and Escape is watched to put it back. Nothing opens again until the drop: the dwell is stopped while
    /// a press lasts.
    private func lift() {
        cancelDwell()
        closeAtOnce(.tabLifted)
        guard let screen, let press else { return }
        startFloat().lift(to: floatPoint(press.tabCenter(for: NSEvent.mouseLocation), on: screen))
        updateEscapeWatch()
    }

    /// Closes an open rail or card with `input` in a transaction that adds no animation. The caller hides the window's
    /// rail in the same turn (`startFloat`), and the view sets its body plainly while it is hidden.
    private func closeAtOnce(_ input: EdgeRailInput) {
        guard railModel.state.isOpen else { return }
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) { send(input) }
    }

    private func startFloat() -> EdgeTabFloat {
        if let float { return float }
        let tab = Self.screenRect(railModel.metrics.restRail, in: panel.frame)
        let metrics = railModel.metrics
        // In tab mode the copy draws the rail shape pushed past its 5 pt tab, as the window does (rail tab mode,
        // 2026-11-17): `tabRise` is how far the tab sits under the shape's top.
        let float = EdgeTabFloat(rail: tab, side: side, rings: railModel.restRings,
                                 restBody: metrics.restBodyHeight, peek: metrics.peek,
                                 tabRise: metrics.tabbed ? EdgeRailMetrics.tabRise : 0,
                                 sharing: panel.sharingType)
        self.float = float
        railModel.tabHidden = true
        return float
    }

    /// Let go: the nearer side of the screen, with the rail's top where the floating copy's top was (rail rings,
    /// 2026-11-13), the copy's center being the pointer less where it was grabbed.
    private func drop(center: CGPoint) {
        guard let screen else {
            putBack()
            return
        }
        let point = dropPoint(center, on: screen)
        let metrics = railModel.metrics
        // The copy's top in window points: the window spans the visible frame, top left origin.
        let top = screen.visibleFrame.maxY - point.y - metrics.restRail.height / 2
        place(side: EdgeDrop.side(pointerX: point.x, screenMinX: screen.frame.minX, screenMaxX: screen.frame.maxX),
              anchor: metrics.anchor(forRestTop: top))
    }

    /// The drop path, also for `island://debug?rail=place`: the floating tab (from the resting tab when nothing was
    /// lifted) glides to `side` at `anchor` on `peekOpen`, then this display's placement and anchor are written (no
    /// other display's, and never Top) and the manager re-places the rail; the floating tab goes once the rail window
    /// shows its own tab there. Landing where the tab already is changes nothing and writes nothing.
    func place(side: EdgeSide, anchor: CGFloat) {
        // Not while the rail is away from its rest place: there is no rest rail on screen to move (edge trigger).
        guard !placing, !closed, !railModel.metrics.away else { return }
        guard let screen, let uuid = screen.uuidString else {
            putBack()
            return
        }
        let target = EdgeRailMetrics(height: screen.visibleFrame.height, layout: railModel.metrics.layout,
                                     anchor: anchor, side: side, tabbed: railModel.metrics.tabbed)
        if target.isSamePlace(as: railModel.metrics) {
            putBack()
            return
        }
        placing = true
        cancelDwell()
        closeAtOnce(.escape)
        let tab = Self.screenRect(target.restRail, in: Self.frame(on: screen, side: side))
        // Stored as the clamp lands it, so the preference names where the rail really is (Review Focus 4).
        let stored = target.clampedAnchor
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
        float.snap(to: Self.screenRect(railModel.metrics.restRail, in: panel.frame), side: side) { [weak self] in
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
        push.hold()
        cancelDwell()
        // The rings held through the drag take their fresh set now the rail is back.
        refreshRings()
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
        ringTimer?.invalidate()
        ringTimer = nil
        settleTimer?.invalidate()
        settleTimer = nil
        restoreTimer?.invalidate()
        restoreTimer = nil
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
        closeTimer?.invalidate()
        closeTimer = nil
        panel.orderOut(nil)
        panel.close()
    }
}
