import AppKit
import OSLog
import IslandCore

/// The island windows (all displays, 2026-11-02): one `IslandWindowController` per display that gets an island
/// (`DisplayChoice`), created and removed as displays connect, disconnect or change and as the choice changes. With
/// any choice but All displays there is exactly one, and it moves with its display as the single window always has.
/// The hover tracking, the drag watcher and the full screen watcher are shared by every window.
@MainActor
final class IslandWindowManager {
    private let model: AppModel
    /// In island order (screen order, the menu bar display first).
    private(set) var controllers: [IslandWindowController] = []
    /// One rail window per edge display (Edge Rail step 2, 2026-11-10; either edge since Isaac 2026-11-11), plus one for
    /// a Top display with a free edge (any display edge, 2026-11-18), kept by display ID.
    private(set) var rails: [EdgeRailController] = []
    /// The rails whose display is an edge display, which is what "the rail" means to the panel route, the menu bar
    /// items and the debug routes (any display edge, 2026-11-18). A Top display's rail only opens from an edge push.
    var edgeRails: [EdgeRailController] { rails.filter { !$0.islandOnTop } }
    /// The live activities as menu bar items, one each (Isaac 2026-11-11), shown while there is a rail.
    private var menuBarActivities: MenuBarActivitiesController?
    private var tracker: MouseTracker?
    private var dragWatcher: DragWatcher?
    private var fullScreenWatcher: FullScreenWatcher?
    private var observers: [NSObjectProtocol] = []
    private var syncPending = false

    init(model: AppModel) {
        self.model = model
        menuBarActivities = MenuBarActivitiesController(model: model, rails: { [weak self] in self?.edgeRails ?? [] },
                                                        islands: { [weak self] in self?.controllers.map(\.displayID) ?? [] })
        sync()

        tracker = MouseTracker(
            targets: { [weak self] in
                (self?.controllers ?? []).map { controller in
                    MouseTracker.Target(display: controller.displayID, panel: controller.panel,
                                        hitTest: { [weak controller] point in controller?.hover(at: point) ?? .none })
                }
            },
            onHoverChange: { [weak model] hover, display in
                guard let model else { return }
                // Reaching an island makes its display the active one before the hover counts there.
                if let display { model.pointerReached(display) }
                model.pointerInside(hover == .island)
                model.childHover(hover == .child)
            },
            onClickOutside: { [weak model] in
                guard let model else { return }
                if model.machine.isExpanded {
                    model.send(.escape)
                } else if !Self.pressIsInMenuBar() {
                    // A press on the card's own menu bar item reaches Island as a press outside it (the menu bar is
                    // another process): closing the card there removed the item before its click landed.
                    model.capture.dismissCard()
                }
            })
        dragWatcher = DragWatcher(
            onChange: { [weak self] dragging in
                guard let self else { return }
                self.model.send(dragging ? .dragStarted : .dragEnded)
                // The pointer may have left while dragging; close if it did.
                if !dragging, self.tracker?.isInside != true { self.model.send(.pointerExited) }
            },
            onTick: { [weak self] in self?.tracker?.update() },
            ignores: { [weak model] in (model?.capture.isDraggingCard ?? false) || (model?.tray.isDraggingOut ?? false) })
        fullScreenWatcher = FullScreenWatcher(model: model) { [weak self] in self?.islandScreens() ?? [] }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.sync() } })
        // Defaults post their change at once, sometimes from inside a SwiftUI layout pass: read the display choice
        // and the screen capture setting on the next run loop turn, once for any number of changes.
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.syncSoon() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandForceNotchChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.sync() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandListDisplays, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.logWindows() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandRailDebug, object: nil, queue: .main
        ) { [weak self] note in
            let tool = note.object as? String
            MainActor.assumeIsolated {
                // `rail=open` opens the edge displays' rails; `rail=close` closes every rail, a Top display's one opened by
                // `rail=edge&display=` included (any display edge, 2026-11-18).
                let rails = tool != nil ? self?.edgeRails : self?.rails
                for rail in rails ?? [] { rail.debugSetOpen(tool != nil, tool: tool.flatMap(EdgeRailTool.init(rawValue:))) }
            }
        })

        // `rail=place`: the first edge rail runs the drop path to that side and height.
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandRailPlaceDebug, object: nil, queue: .main
        ) { [weak self] note in
            let request = note.object as? RailPlaceRequest
            MainActor.assumeIsolated {
                guard let request, let rail = self?.edgeRails.first else { return }
                rail.place(side: request.side, anchor: request.anchor ?? rail.anchor)
            }
        })

        // `rail=edge`: the rail for `display=` (any rail, a Top display's included) opens as if that edge were pushed
        // there, and waits for the pointer. With no `display=` it is the first edge rail, else the first rail. A
        // `display=` that matches no rail does nothing.
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandRailEdgeDebug, object: nil, queue: .main
        ) { [weak self] note in
            let request = note.object as? RailEdgeRequest
            MainActor.assumeIsolated {
                guard let request, let self else { return }
                let rail: EdgeRailController?
                if let id = request.display {
                    rail = self.rails.first { $0.displayID == id }
                    if rail == nil {
                        Logger(subsystem: "com.4thstreet.island", category: "display")
                            .notice("rail=edge: no rail on display=\(id), nothing opened")
                    }
                } else {
                    rail = self.edgeRails.first ?? self.rails.first
                }
                guard let rail else { return }
                rail.openFromEdge(side: request.side, y: request.y, waitsForPointer: true)
            }
        })

        observers.append(NotificationCenter.default.addObserver(
            forName: .islandRailCardDebug, object: nil, queue: .main
        ) { [weak self] note in
            let tool = (note.object as? String).flatMap(EdgeRailTool.init(rawValue:))
            MainActor.assumeIsolated {
                guard let tool else { return }
                // Never takes the keyboard from the app in front: the route is for checks while someone works.
                for rail in self?.edgeRails ?? [] { rail.open(tool, takesKeyboard: false) }
            }
        })

        observers.append(NotificationCenter.default.addObserver(
            forName: .islandMenuBarPressDebug, object: nil, queue: .main
        ) { [weak self] note in
            let id = note.object as? String
            MainActor.assumeIsolated { if let id { self?.menuBarActivities?.debugPress(id) } }
        })

        model.onHiddenChange = { [weak self] in
            self?.tracker?.update()
            for rail in self?.rails ?? [] { rail.hiddenChanged() }
            self?.model.agents.prompts.disarmKeys()
            // A hidden card must not keep the keyboard its click took.
            for controller in self?.controllers ?? [] where self?.model.isHidden(on: controller.displayID) == true {
                controller.releaseKeyboardIfCollapsed()
            }
            self?.menuBarActivities?.refresh()
        }
        // On the next turn of the run loop: a hover change can publish to the hub, which refreshes the model again.
        model.onShapeChange = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.tracker?.update() } }
        }
        // No top island to show the panel (every chosen display is a Right edge one), or the pointer is on a Right
        // edge display in a mixed setup: that rail's card opens for the tab instead and the panel never opens.
        model.opensOnRail = { [weak self] tab, explicit in
            guard let self else { return false }
            let railID = PanelRoute.rail(underPointer: ScreenLocator.displayUnderPointer(),
                                         rails: self.edgeRails.map(\.displayID), islands: self.controllers.map(\.displayID))
            guard let rail = self.edgeRails.first(where: { $0.displayID == railID }) else { return false }
            rail.openForPanel(tab: tab, explicit: explicit)
            return true
        }
        model.onTraySelectionChange = { [weak self] in
            for rail in self?.rails ?? [] { rail.trayHoldChanged() }
        }
        // The menu bar items follow the activities on every refresh; an item whose chip is unchanged redraws nothing. A
        // permission prompt coming or going is such a refresh, and an open Agents card on a rail grows or shrinks with it.
        model.onChipSourceChange = { [weak self] in
            self?.menuBarActivities?.refresh()
            for rail in self?.rails ?? [] { rail.promptsChanged() }
            // On the next turn, when the islands show what this refresh chose.
            DispatchQueue.main.async {
                MainActor.assumeIsolated { for controller in self?.controllers ?? [] { controller.permissionCardMayHaveGone() } }
            }
        }
        model.agents.prompts.onEmptied = { [weak self] in
            for controller in self?.controllers ?? [] { controller.releaseKeyboardIfCollapsed() }
            for rail in self?.rails ?? [] { rail.promptsEmptied() }
        }
        KeyboardHandBack.release = { [weak self] in
            self?.model.agents.prompts.disarmKeys()
            for controller in self?.controllers ?? [] { controller.releaseKeyboard() }
            for rail in self?.rails ?? [] { rail.releaseKeyboard() }
        }
        menuBarActivities?.onPromptOpened = { [weak self] in
            guard let self, self.activeController?.openedFromMenuBar() != true else { return }
            // The rail the click opened has the keyboard; another display's may be open too.
            let rails = self.edgeRails.sorted { $0.panel.isKeyWindow && !$1.panel.isKeyWindow }
            _ = rails.contains { $0.openedFromMenuBar() }
        }
        model.onCollapseRails = { [weak self] in
            for rail in self?.rails ?? [] { rail.collapse() }
        }
        model.onExpandedChange = { [weak self] expanded, explicit in
            guard let self else { return }
            // A click on the child opens the panel under a pointer that has not moved: it is over the panel now.
            self.tracker?.update()
            // One thing open per display: the panel opening closes that display's open rail (any display edge,
            // 2026-11-18). The rail's own `onOpened` only acts when the panel is open, so the two never ping-pong.
            if expanded, let rail = self.rails.first(where: { $0.displayID == self.model.activeDisplayID }), rail.isOpen {
                rail.collapse()
            }
            // The panel opens on the active display only; closing reaches every window, so whichever was key lets go.
            for controller in self.controllers where !expanded || controller.displayID == self.model.activeDisplayID {
                controller.expandedChanged(expanded, explicit: explicit)
            }
        }
        // The panel's Tray hold only; a rail's Tray card takes the keyboard through `onTraySelectionChange`, so in a
        // mixed setup the top island no longer takes it for a selection made on the rail (step 2 ledger minor).
        model.onWantsKeyboard = { [weak self] in self?.activeController?.takeKeyboard() }
        model.capture.menuAnchor = { [weak self] in self?.activeController?.menuAnchor() }
        model.capture.activateDisplayUnderPointer = { [weak self] in self?.model.activateDisplayUnderPointer() }
        model.capture.pointerIsOverIsland = { [weak self] in
            self?.activeController?.hover(at: NSEvent.mouseLocation) == .island
        }
    }

    private var activeController: IslandWindowController? {
        controllers.first { $0.displayID == model.activeDisplayID }
    }

    /// The screens the full screen watcher covers: those with a top island and those with a rail, so "Hide in full
    /// screen apps" hides the rail as it does the island (stress test 2026-11-11).
    /// Whether the pointer is in a screen's menu bar (`MenuBarStrip`), for a press just made.
    private static func pressIsInMenuBar() -> Bool {
        MenuBarStrip.contains(NSEvent.mouseLocation,
                              screens: NSScreen.screens.map { MenuBarStrip.Screen(frame: $0.frame, visibleFrame: $0.visibleFrame) },
                              minimumHeight: NSStatusBar.system.thickness)
    }

    private func islandScreens() -> [NSScreen] {
        let ids = Set(controllers.map(\.displayID) + rails.map(\.displayID))
        return NSScreen.screens.filter { ids.contains($0.displayID) }
    }

    private func syncSoon() {
        guard !syncPending else { return }
        syncPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.syncPending = false
                self.sync()
            }
        }
    }

    /// Makes the windows match the display choice and the connected screens, and places each on its screen.
    func sync() {
        let chosen = ScreenLocator.screens(for: Prefs.string(.display))
        // With no screen at all, keep the windows where they are; the next screen change places them.
        guard !chosen.isEmpty else { return }
        // An edge display (left or right) gets the rail instead of the island; the island logic below sees the Top
        // screens only.
        let screens = chosen.filter { $0.placement == .top }
        let railsBefore = rails.map(\.displayID)
        let edgeRailsBefore = edgeRails.map(\.displayID)
        // Edge displays get the rail instead of the island; a Top display with a free edge gets one as well, which
        // only opens from a push (any display edge, 2026-11-18).
        syncRails(on: chosen.filter { screen in
            guard screen.placement.edgeSide == nil else { return true }
            let others = NSScreen.screens.filter { $0.displayID != screen.displayID }.map(\.frame)
            let spans = EdgeTrigger.spans(frame: screen.frame, visible: screen.visibleFrame, others: others)
            return EdgeTrigger.wantsRail(islandOnTop: true,
                                         spans: EdgeTrigger.wholeSides(spans, frame: screen.frame, others: others))
        })
        let wanted = screens.map(\.displayID)
        var kept: [IslandWindowController] = []
        var spare = controllers.filter { !wanted.contains($0.displayID) }
        for screen in screens {
            if let existing = controllers.first(where: { $0.displayID == screen.displayID }) {
                kept.append(existing)
            } else if wanted.count == 1, let moving = spare.first {
                // A single island moves to its new display, as the one window always did.
                spare.removeFirst()
                moving.scene.displayID = screen.displayID
                kept.append(moving)
            } else {
                kept.append(IslandWindowController(model: model, scene: IslandScene(displayID: screen.displayID)))
            }
        }
        for controller in spare { controller.close() }
        let changed = kept.map(\.displayID) != controllers.map(\.displayID) || !spare.isEmpty
        controllers = kept
        var styleChanged = false
        for (controller, screen) in zip(kept, screens) {
            styleChanged = controller.reposition(on: screen) || styleChanged
            controller.applySharing()
        }
        // With every chosen display on the rail there are no scenes, so `setScenes` gets an empty list and the active
        // display is none until a Top display returns.
        if changed { model.setScenes(kept.map(\.scene), underPointer: ScreenLocator.displayUnderPointer()) }
        // A rail coming or going changes what the full screen watcher covers, as an island does.
        if changed || rails.map(\.displayID) != railsBefore { fullScreenWatcher?.check() }
        // The menu bar items show only while there is a rail, and drop what a native island on a rail display shows.
        if edgeRails.map(\.displayID) != edgeRailsBefore { menuBarActivities?.refresh() }
        if changed { tracker?.update() }
        model.sceneMetricsChanged(styleChanged: styleChanged)
        model.topIslandDisplays = Set(kept.map(\.displayID))
    }

    /// Makes the rail windows match the screens that get one: one per display (an edge display, or a Top display with a
    /// free edge, any display edge 2026-11-18), created and closed as displays and placements change. A rail moving from one edge to the other is the same window, placed again.
    private func syncRails(on screens: [NSScreen]) {
        let wanted = Set(screens.map(\.displayID))
        for rail in rails where !wanted.contains(rail.displayID) { rail.close() }
        var kept: [EdgeRailController] = []
        for screen in screens {
            let rail = rails.first { $0.displayID == screen.displayID }
                ?? EdgeRailController(model: model, displayID: screen.displayID)
            // A dropped tab wrote its placement and anchor: place every window from them now, not a turn later.
            rail.onPlaced = { [weak self] in self?.sync() }
            // One thing open per display: a rail opening closes its display's open top island panel.
            rail.onOpened = { [weak self, weak rail] in
                guard let self, let rail, self.model.machine.isExpanded,
                      self.model.activeDisplayID == rail.displayID else { return }
                self.model.send(.escape)
            }
            rail.reposition(on: screen)
            rail.applySharing()
            kept.append(rail)
        }
        rails = kept
    }

    // MARK: Debug

    /// `island://debug?displays=list`: each island window's display, name, frame, style and whether it is active, to
    /// the log (subsystem com.4thstreet.island, category display).
    func logWindows() {
        let log = Logger(subsystem: "com.4thstreet.island", category: "display")
        log.notice("choice=\(Prefs.string(.display), privacy: .public) windows=\(self.controllers.count) active=\(self.model.activeDisplayID.map(String.init) ?? "none", privacy: .public)")
        for controller in controllers {
            let screen = NSScreen.screens.first { $0.displayID == controller.displayID }
            let frame = controller.panel.frame
            let style = controller.scene.metrics.isNotchStyle ? "notch" : "floating"
            log.notice("display=\(controller.displayID) name=\(screen?.localizedName ?? "?", privacy: .public) frame=\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width))x\(Int(frame.height)) style=\(style, privacy: .public) shape=\(controller.scene.shapeKind.rawValue, privacy: .public) active=\(controller.scene.isActive) hidden=\(self.model.isHidden(on: controller.displayID))")
        }
        // `rest` is the rest rail in the same AppKit screen points as `frame` (rail rings, 2026-11-13), for crops.
        for rail in rails {
            let frame = rail.panel.frame
            let rest = rail.restRailScreenFrame
            log.notice("display=\(rail.displayID) placement=\(rail.islandOnTop ? "top" : rail.side.rawValue, privacy: .public) anchor=\(Double(rail.anchor)) frame=\(Int(frame.minX)),\(Int(frame.minY)),\(Int(frame.width))x\(Int(frame.height)) rest=\(Double(rest.minX)),\(Double(rest.minY)),\(Double(rest.width))x\(Double(rest.height)) placements=\(Prefs.string(.placements), privacy: .public) anchors=\(Prefs.string(.edgeAnchors), privacy: .public)")
        }
    }
}
