import SwiftUI
import IslandCore

/// Owns the island's state: which activity wins, which shape to draw, and how to animate between them.
@MainActor
final class AppModel: ObservableObject {
    /// The active display's metrics (each island window draws with its own, `IslandScene`); the Settings previews
    /// follow these.
    @Published private(set) var metrics = IslandMetrics(menuBarHeight: 30)
    @Published private(set) var machine = IslandStateMachine()
    /// One per island window, in island order (all displays, 2026-11-02). Set by `IslandWindowManager`.
    private(set) var scenes: [IslandScene] = []
    /// The display whose island follows the pointer: its hover, its press and the open panel (`ActiveDisplay`).
    @Published private(set) var activeDisplayID: CGDirectDisplayID?
    private var active = ActiveDisplay()
    @Published var agentsWorking = false
    @Published var isUserHidden = false {
        didSet { if isUserHidden != oldValue { hiddenChanged() } }
    }
    /// Whether the frontmost app fills any screen, kept by `FullScreenWatcher`. Screen breaks pause for it.
    var frontmostIsFullScreen = false
    /// The displays whose island is faded out because the frontmost app is full screen there (`FullScreenWatcher`).
    @Published var hiddenForFullScreen: Set<CGDirectDisplayID> = [] {
        didSet { if hiddenForFullScreen != oldValue { hiddenChanged() } }
    }
    /// True while the active island is faded out; it then takes no hover or clicks, so nothing invisible eats them.
    var isHidden: Bool { activeDisplayID.map(isHidden(on:)) ?? isUserHidden }
    /// True while the island on `display` is faded out.
    func isHidden(on display: CGDirectDisplayID) -> Bool { isUserHidden || hiddenForFullScreen.contains(display) }
    /// Set by the window controller so the hit area updates the moment the island hides or shows.
    var onHiddenChange: (() -> Void)?
    /// Set by the window controller so the hit area follows the shape (and the child circle) under a pointer that
    /// has not moved: a peek growing under it, a panel shrinking away from it.
    var onShapeChange: (() -> Void)?
    /// Debug-only, in-memory simulation of a physical notch (`island://debug?forceNotch=on|off`), so
    /// notch style can be checked on a Mac with no notch. Never persisted; the window controller mixes
    /// this into whatever `ScreenLocator` reports for the real screen.
    @Published var notchOverride: CGSize? {
        didSet { NotificationCenter.default.post(name: .islandForceNotchChanged, object: nil) }
    }

    let hub: ActivityHub
    let media: MediaFeature
    let calendar: CalendarFeature
    let agents: AgentsFeature
    let tray: TrayFeature
    let screenshots: ScreenshotFeature
    let downloads: DownloadsFeature
    let clipboard: ClipboardFeature
    let hud: HUDFeature
    let trackpad: TrackpadFeature
    let power: PowerFeature
    let accessories: AccessoryFeature
    let welcome: WelcomeFeature
    let utilities: UtilitiesFeature
    let breaks: BreaksFeature
    let capture: CaptureFeature
    let annotate: AnnotateFeature
    /// CPU and memory for the Now Playing glance card; samples only while that tab or a rail's Now Playing card is open.
    let stats = SystemStatsSampler()
    /// The displays whose edge rail shows its Now Playing card, which never expands the machine (final review
    /// 2026-11-10). Set by `EdgeRailController`.
    private var railMediaDisplays: Set<CGDirectDisplayID> = []
    /// The displays whose edge rail shows its Tray card. The Tray's selection and open stacks last while one does, as
    /// they do while the panel's Tray tab is open (stress test 2026-11-11). Set by `EdgeRailController`.
    private var railTrayDisplays: Set<CGDirectDisplayID> = []
    private var arbiter = ActivityArbiter()
    private var features: [IslandFeature] = []
    private var ticker: Timer?
    private var hoverWork: DispatchWorkItem?
    private var exitWork: DispatchWorkItem?
    private var isPressed = false
    private var childHovering = false
    /// The pointer is over the island right now, with no hover delay: it drives the hover scale.
    private var pointerOver = false
    private var childPressed = false
    private var defaultsObserver: NSObjectProtocol?

    init() {
        let hub = ActivityHub()
        self.hub = hub
        // Features: construct
        self.media = MediaFeature(hub: hub)
        self.calendar = CalendarFeature(hub: hub)
        self.agents = AgentsFeature(hub: hub)
        let tray = TrayFeature(hub: hub)
        self.tray = tray
        self.screenshots = ScreenshotFeature(hub: hub, tray: tray)
        self.downloads = DownloadsFeature(hub: hub)
        self.clipboard = ClipboardFeature(hub: hub)
        self.hud = HUDFeature(hub: hub)
        self.trackpad = TrackpadFeature(hud: hud)
        self.power = PowerFeature(hub: hub)
        self.accessories = AccessoryFeature(hub: hub)
        self.welcome = WelcomeFeature(hub: hub)
        self.utilities = UtilitiesFeature(hub: hub)
        self.breaks = BreaksFeature(hub: hub)
        self.capture = CaptureFeature(hub: hub, tray: tray)
        self.annotate = AnnotateFeature(tray: tray, capture: capture)
        // The accessory capsule's art height, so the headphones' animation can be decoded at that size ahead of time.
        accessories.artHeight = { [weak self] in
            (self?.metrics.capsuleHeight ?? 24) * (1 - 2 * AccessoryCompactView.artInset)
        }
        hub.onUpdate = { [weak self] update in self?.apply(update) }
        // Features: register
        register(media)
        register(calendar)
        register(agents)
        register(tray)
        register(screenshots)
        register(downloads)
        register(clipboard)
        register(hud)
        register(trackpad)
        register(power)
        register(accessories)
        register(welcome)
        register(utilities)
        register(breaks)
        register(capture)
        tray.onSelectionChange = { [weak self] in self?.syncTrayHold() }
        tray.onDroppedElsewhere = { [weak self] in self?.send(.escape) }
        capture.onEdit = { [weak self] item in self?.annotate.open(item) }
        tray.onEdit = { [weak self] item in if FeatureSwitch.capture.isOn { self?.annotate.open(item) } }
        capture.isOnBreak = { [weak self] in self?.breaks.onBreak != nil }
        breaks.screenRecording = { [weak self] in self?.capture.isRecordingScreen ?? false }
        breaks.frontmostIsFullScreen = { [weak self] in self?.frontmostIsFullScreen ?? false }
        breaks.calendarCallInProgress = { [weak self] in
            guard let self else { return false }
            return EventPicker.callInProgress(self.calendar.events, now: Date()) != nil
        }
        breaks.mediaIsPlaying = { [weak self] in self?.media.nowPlaying?.isPlaying ?? false }
        breaks.sendMedia = { [weak self] command in self?.media.send(command) }
        trackpad.sendMedia = { [weak self] command in self?.media.send(command) ?? false }
        // An open rail card folds away too, so the AirDrop picker never shows under it (stress test 2026-11-11).
        tray.collapseIsland = { [weak self] in
            guard let self else { return }
            if self.machine.isExpanded { self.send(.escape) }
            self.onCollapseRails?()
        }
        agents.onWorkingChange = { [weak self] working in
            guard let self, self.agentsWorking != working else { return }
            self.agentsWorking = working
        }
    }

    /// Settings > Island > Glass panel.
    var glassPanel: Bool { Prefs.bool(.glassPanel) }
    /// The glass shows while the panel is open; the root view fades it in and out on this, not on the shape.
    var showsGlass: Bool { machine.isExpanded && glassPanel }
    var showsOutline: Bool { Prefs.bool(.contrastOutline) }

    // MARK: Displays (all displays, 2026-11-02)

    /// The active display's island, which follows the state machine.
    var activeScene: IslandScene? { scenes.first { $0.displayID == activeDisplayID } }
    /// What the active island shows.
    var primary: LiveActivity? { activeScene?.primary }
    var shapeKind: IslandShapeKind { activeScene?.shapeKind ?? .idle }
    var child: LiveActivity? { activeScene?.child }

    /// The displays that show a top island, set by `IslandWindowManager` after each sync. With none (only the rail) the
    /// HUD leaves the volume and brightness keys to macOS (final review 2026-11-10); with some, it takes a key only
    /// while the pointer is on one of them, so on a rail display the keys reach macOS and its own overlay shows there
    /// (stress test 2026-11-11, Isaac 2026-11-11).
    var topIslandDisplays: Set<CGDirectDisplayID> = [] {
        didSet {
            hud.topIslandShown = !topIslandDisplays.isEmpty
            hud.topIslandDisplays = topIslandDisplays
        }
    }

    /// The window manager's islands changed. An active display that went away closes the panel (`ActiveDisplay`).
    func setScenes(_ newScenes: [IslandScene], underPointer: CGDirectDisplayID?) {
        scenes = newScenes
        let lost = active.islandsChanged(newScenes.map(\.displayID), underPointer: underPointer)
        activeChanged(closingPanel: lost)
    }

    /// The pointer entered, clicked or dragged onto the island on `display`. The panel never moves between displays:
    /// one open elsewhere closes first.
    func pointerReached(_ display: CGDirectDisplayID) {
        guard active.pointerReached(display, islands: scenes.map(\.displayID)) else { return }
        activeChanged(closingPanel: true)
    }

    /// A shortcut that drops something from the island (the capture menu) uses the display under the pointer, as
    /// opening does. A panel open on another display closes first.
    func activateDisplayUnderPointer() {
        guard active.opening(underPointer: ScreenLocator.displayUnderPointer(), islands: scenes.map(\.displayID)) else {
            return
        }
        activeChanged(closingPanel: true)
    }

    /// A scene's screen metrics changed: the Settings previews follow the active one, and a change of style changes
    /// what may hold the pill.
    func sceneMetricsChanged(styleChanged: Bool) {
        syncActiveMetrics()
        if styleChanged { refresh() }
    }

    private func activeChanged(closingPanel: Bool) {
        if activeDisplayID != active.id { activeDisplayID = active.id }
        for scene in scenes { scene.setActive(scene.displayID == active.id) }
        syncActiveMetrics()
        if closingPanel, machine.isExpanded { send(.escape) } else { refresh() }
    }

    /// The offscreen Settings render (`--render-settings`) has no island windows: it sets the previews' metrics itself.
    func updateMetrics(_ newMetrics: IslandMetrics) {
        if newMetrics != metrics { metrics = newMetrics }
    }

    private func syncActiveMetrics() {
        if let next = activeScene?.metrics, next != metrics { metrics = next }
    }

    /// Hiding closes an open panel and resets hover, so nothing is left open under an invisible island.
    private func hiddenChanged() {
        if isHidden { send([.escape, .pointerExited]) }
        onHiddenChange?()
    }

    func register(_ feature: IslandFeature) {
        features.append(feature)
    }

    func start() {
        reloadPrefs()
        for feature in features { feature.syncWithPrefs() }
        defaultsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.prefsChanged() }
        }
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Date()
                self.hub.tick(now)
                self.refresh(now: now)
            }
        }
    }

    /// UserDefaults posts its change notification on the writing thread, at once, and AppKit writes defaults during
    /// SwiftUI layout (the Settings window's split view and frame autosave). Reloading right there published the state
    /// machine, `objectWillChange` and every feature's state from inside a view update: the bursts of 16 to 20
    /// "Publishing changes from within view updates" warnings (2026-10-27, 10-29 and 10-30, one instant each). The
    /// reload now runs on the next turn of the main run loop, once for any number of changes.
    private func prefsChanged() {
        guard !prefsReloadPending else { return }
        prefsReloadPending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.prefsReloadPending = false
                self.reloadPrefs()
                for feature in self.features { feature.syncWithPrefs() }
            }
        }
    }

    private var prefsReloadPending = false

    func reloadPrefs() {
        machine.expandOnHover = Prefs.bool(.expandOnHover)
        let enabled = FeatureSwitch.enabledNow
        if enabled != enabledFeatures {
            enabledFeatures = enabled
            // A tab switched off moves the panel to the first visible one.
            machine.hiddenTabs = FeatureSwitch.hiddenTabs(enabled: enabled)
            if machine.selectedTab != .tray, railTrayDisplays.isEmpty { tray.clearSelection() }
            syncStats()
        }
        objectWillChange.send()
    }

    /// The switches in Settings > General > Features that are on: the panel's tabs and header icons and the
    /// Settings sidebar follow them.
    private(set) var enabledFeatures = Set(FeatureSwitch.allCases)

    var visibleTabBarTabs: [PanelTab] { PanelTab.tabBarCases.filter { !machine.hiddenTabs.contains($0) } }

    func apply(_ update: ActivityUpdate) {
        arbiter.apply(update)
        refresh()
    }

    func send(_ input: IslandInput) {
        // A click on the collapsed island acts on its activity when that activity has its own click; otherwise it
        // opens the panel.
        if input == .click, !machine.isExpanded, let id = primary?.id, activateActivity(id) { return }
        send([input])
    }

    /// What a click on an activity does when it does something other than open a card (final review 2026-11-11: the
    /// island and the menu bar items share it). True when it acted, false to leave the click to the caller, which
    /// opens the panel or the card.
    /// - The recording's countdown cancels; its pill opens its controls (the controls card's own buttons take their
    ///   clicks, so the card itself is left alone), and its menu bar item stops it (`RecordingClick`).
    /// - The capture countdown cancels.
    /// - The "Allow Screen Recording" peek opens the Screen Recording pane.
    /// - A waiting agent jumps straight to its app, when that app can be found.
    func activateActivity(_ id: String, from source: RecordingClick.Source = .island) -> Bool {
        switch id {
        case RecordingFlow.activityID:
            switch RecordingClick.make(from: source, isRecording: capture.recording.isRecording,
                                       controlsShown: arbiter.activities[id]?.presentation == .card) {
            case .stop: capture.recording.stop()
            case .showControls: capture.recording.showControls(true)
            case .leave: return false
            }
            return true
        case CaptureFeature.timerID:
            capture.cancelTimer()
            return true
        case CaptureFeature.permissionID:
            capture.openPrivacy()
            return true
        case PermissionCard.activityID:
            // Left to the caller, which opens the Agents card with the answer buttons: a click on the prompt's menu bar
            // item never jumps to the terminal, Jump does (Isaac 2026-12-22: "build both with the menu bar change").
            return false
        default:
            return arbiter.activities[id]?.kind == .agentWaiting && agents.focus(activityID: id)
        }
    }

    /// A click on an activity's menu bar item: a screenshot opens in the markup editor (Isaac 2026-11-24; its capture
    /// card closes, as with the card's own Edit), anything else is `activateActivity`.
    func activateFromMenuBar(_ id: String) -> Bool {
        guard let item = menuBarMarkup(id) else { return activateActivity(id, from: .menuBar) }
        if id == CaptureFeature.cardID { capture.edit() } else { tray.open(item) }
        return true
    }

    /// The screenshot a click on that menu bar item opens, nil when the click is for something else.
    func menuBarMarkup(_ id: String) -> TrayItem? {
        guard FeatureSwitch.capture.isOn else { return nil }
        return MenuBarMarkup.target(activity: id, card: capture.card?.item, saved: screenshots.lastSavedItem)
    }

    /// What `activateFromMenuBar` would do for `id`, for VoiceOver's help on a menu bar item (final review 2026-11-11);
    /// nil when the click is left to the caller.
    func activityHelp(_ id: String) -> String? {
        switch id {
        case RecordingFlow.activityID:
            return capture.recording.isRecording ? "Stops the recording" : "Cancels the recording countdown"
        case CaptureFeature.timerID:
            return "Cancels the capture countdown"
        case CaptureFeature.permissionID:
            return "Opens Screen Recording in Privacy & Security settings"
        default:
            guard arbiter.activities[id]?.kind == .agentWaiting, let name = agents.appName(activityID: id) else { return nil }
            return "Switches to \(name)"
        }
    }

    /// Applies several inputs as one state update. Mutating a local copy and publishing it once, instead of
    /// mutating `machine` per input, keeps SwiftUI from ever observing an intermediate value: for example
    /// `.swipeDown` briefly selecting the primary activity's tab before a following `.selectTab` overrides it.
    /// Debug URLs (open, then select a specific tab) rely on this. With a per-input publish, the render pass
    /// that follows the Apple Event can land between the two publishes and commit that intermediate tab to
    /// screen with nothing after it to correct it.
    /// `takesKeyboard` false (a debug URL while a permission prompt waits) opens without making the panel or the rail key.
    func send(_ inputs: [IslandInput], takesKeyboard: Bool = true) {
        guard !inputs.isEmpty else { return }
        // Opening from the menu bar item or a debug URL opens on the display under the pointer (all displays).
        if !machine.isExpanded, inputs.contains(.swipeDown),
           active.opening(underPointer: ScreenLocator.displayUnderPointer(), islands: scenes.map(\.displayID)) {
            activeChanged(closingPanel: false)
        }
        let wasExpanded = machine.isExpanded
        var next = machine
        for input in inputs { next.handle(input, primary: inputPrimary) }
        // Opening with no top island to show the panel, or with the pointer on a rail display: that rail opens the
        // card for the tab instead and the panel stays shut, so no top island elsewhere opens even for a moment
        // (final review 2026-11-10).
        // A click (on the island or its child) or a swipe down (also what the menu bar item and debug URLs send) is
        // explicit intent; opening on hover is not, so a hover-opened panel takes the keyboard only once it is clicked
        // or the tray has a selection (`IslandWindowController`). A rail card opened in its place follows the same rule.
        let explicit = takesKeyboard && inputs.contains { input in
            if case .clickChild = input { return true }
            return input == .click || input == .swipeDown
        }
        if !wasExpanded, next.isExpanded, opensOnRail?(next.selectedTab, explicit) == true { return }
        machine = next
        // The tray's selection and open stacks last only while the Tray tab, or a rail's Tray card, is open.
        if !machine.isExpanded || machine.selectedTab != .tray, railTrayDisplays.isEmpty {
            tray.clearSelection()
            if !machine.isExpanded, !tray.openStacks.isEmpty { tray.openStacks = [] }
        }
        syncStats()
        refresh()
        if machine.isExpanded != wasExpanded { onExpandedChange?(machine.isExpanded, explicit) }
    }

    /// The rail on `display` opened or left its Now Playing card.
    func setRailShowsMedia(_ shows: Bool, on display: CGDirectDisplayID) {
        let next = shows ? railMediaDisplays.union([display]) : railMediaDisplays.subtracting([display])
        guard next != railMediaDisplays else { return }
        railMediaDisplays = next
        syncStats()
    }

    /// The rail on `display` opened or left its Tray card. With no Tray card left open and no Tray tab showing, the
    /// selection and open stacks are cleared, as the panel clears them when it closes (stress test 2026-11-11).
    func setRailShowsTray(_ shows: Bool, on display: CGDirectDisplayID) {
        let next = shows ? railTrayDisplays.union([display]) : railTrayDisplays.subtracting([display])
        guard next != railTrayDisplays else { return }
        railTrayDisplays = next
        guard next.isEmpty, !(machine.isExpanded && machine.selectedTab == .tray) else { return }
        tray.clearSelection()
        if !tray.openStacks.isEmpty { tray.openStacks = [] }
    }

    private func syncStats() {
        stats.setActive((machine.isExpanded && machine.selectedTab == .media) || !railMediaDisplays.isEmpty)
    }

    /// The primary as the state machine sees it. The "Allow Screen Recording" peek opens System Settings on a click
    /// (`send(_:)` above), so it is click actionable too: it comes from Capture's shared peek helper, which has no
    /// flag of its own.
    private var inputPrimary: LiveActivity? {
        guard var current = primary, current.id == CaptureFeature.permissionID else { return primary }
        current.clickActionable = true
        return current
    }

    /// Set by the window controller: the panel takes the keyboard (for Escape) only when opened on purpose,
    /// and gives it back as soon as it closes. Arguments: expanded, opened by explicit intent.
    var onExpandedChange: ((Bool, Bool) -> Void)?
    /// Set by the window controller: makes the open panel key, for a tray selection made in a panel opened on hover.
    var onWantsKeyboard: (() -> Void)?
    /// Set by the window manager: the Tray selection changed, for the rails, whose Tray card holds open and takes the
    /// keyboard while it has one (stress test 2026-11-11).
    var onTraySelectionChange: (() -> Void)?
    /// Set by the window manager: closes every open rail, as `collapseIsland` closes the panel.
    var onCollapseRails: (() -> Void)?
    /// Set by the window manager (`PanelRoute`): opens a rail's card for the tab the panel was about to open on and
    /// returns true, or returns false to leave it to the top island. Arguments: the tab, opened by explicit intent.
    var opensOnRail: ((PanelTab, Bool) -> Bool)?
    /// What the menu bar activity items consume (Isaac 2026-11-11: live activities move to the menu bar, one item
    /// each): the winning activity as `refresh` asked for it and every live activity by rank.
    private(set) var chipSource: (primary: LiveActivity?, ranked: [LiveActivity]) = (nil, [])
    /// Set by the window manager: hands `chipSource` to the menu bar items after each refresh; an item whose chip is
    /// unchanged redraws nothing.
    var onChipSourceChange: (() -> Void)?

    /// Recomputes the winning activity and every island's shape; animates only when something visible changes.
    func refresh(now: Date = Date()) {
        arbiter.prune(now: now)
        // Asked once, in the active display's style: asking starts a notice's time on screen. An island of the other
        // style asks again without starting anything, so in notch style the break live activity keeps to the side
        // circle (`LiveActivity.preferSideCircle`) while a floating island shows it as its pill.
        let activeStyle = activeScene?.metrics.isNotchStyle ?? metrics.isNotchStyle
        let shared = arbiter.primary(now: now, notchStyle: activeStyle)
        chipSource = (shared, arbiter.ranked(now: now))
        onChipSourceChange?()
        var moved = false
        for scene in scenes {
            let notchStyle = scene.metrics.isNotchStyle
            let primary = notchStyle == activeStyle ? shared : arbiter.candidate(now: now, notchStyle: notchStyle)
            // Only the active island follows hover and the open panel; the others draw the collapsed form.
            let follows = scene.displayID == activeDisplayID ? machine : machine.passive
            moved = scene.show(primary: primary, child: arbiter.child(now: now, notchStyle: notchStyle), machine: follows,
                               cardHeight: { [agents] in
                                   primary?.id == PermissionCard.activityID ? agents.prompts.islandCardHeight(width: $0) : nil
                               }) || moved
        }
        if child == nil, childHovering || childPressed {
            childHovering = false
            childPressed = false
        }
        updateChildScale()
        updateScale()
        if moved { onShapeChange?() }
    }

    /// The panel holds open while the Tray tab has a selection. When the hold ends with the pointer already outside
    /// (Done, or the last selected item removed), the panel closes as if the pointer had just left.
    func syncTrayHold() {
        onTraySelectionChange?()
        let hold = machine.isExpanded && machine.selectedTab == .tray && !tray.selection.isEmpty
        // A selection is for the keyboard too (Escape, Command-A, Command-C), even in a panel opened on hover.
        if hold { onWantsKeyboard?() }
        guard hold != machine.holdsOpen else { return }
        var next = machine
        next.holdsOpen = hold
        machine = next
        if !hold, machine.isExpanded, !machine.isHovering { send(.pointerExited) }
    }

    // MARK: Pointer and press

    func pointerInside(_ inside: Bool) {
        capture.cardHover(inside)
        // While recording, the pointer over the island shows the recording's controls instead of opening the panel.
        if capture.recording.isRecording, !machine.isExpanded {
            hoverWork?.cancel()
            exitWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.capture.recording.showControls(inside) }
            }
            if inside { hoverWork = work } else { exitWork = work }
            DispatchQueue.main.asyncAfter(deadline: .now() + (inside ? Prefs.double(.hoverDelay) : 0.6), execute: work)
            setPointerOver(false)
            return
        }
        // The hover scale answers at once; the hover delay only holds back opening the panel (stress test 2026-10-30).
        setPointerOver(inside)
        hoverWork?.cancel()
        exitWork?.cancel()
        let delay = inside ? Prefs.double(.hoverDelay) : (machine.isExpanded ? 0.35 : 0)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.send(inside ? .pointerEntered : .pointerExited) }
        }
        if inside { hoverWork = work } else { exitWork = work }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func setPointerOver(_ over: Bool) {
        guard pointerOver != over else { return }
        pointerOver = over
        updateScale()
    }

    /// The pointer is over the child circle (no delay: it only scales the circle, it never opens anything).
    func childHover(_ inside: Bool) {
        guard childHovering != inside else { return }
        childHovering = inside
        updateChildScale()
    }

    func setChildPressed(_ pressed: Bool) {
        childPressed = pressed
        updateChildScale()
    }

    /// A click on the child circle opens the panel on that activity's page (break: Breaks, timer: Timer, Now Playing:
    /// Media), whatever the island itself shows.
    func clickChild() {
        guard let child else { return }
        send([.clickChild(child.kind)])
    }

    /// Only the active island's child is hovered or pressed.
    private func updateChildScale() {
        for scene in scenes {
            let follows = scene.displayID == activeDisplayID
            scene.updateChildScale(hovering: follows && childHovering, pressed: follows && childPressed)
        }
    }

    func setPressed(_ pressed: Bool) {
        isPressed = pressed
        updateScale()
    }

    /// Only the active island is pressed or hovered; the others rest at their own size.
    private func updateScale() {
        for scene in scenes {
            let follows = scene.displayID == activeDisplayID
            scene.updateScale(expanded: follows && machine.isExpanded, pressed: follows && isPressed,
                              pointerOver: follows && pointerOver)
        }
    }

    func handleSwipe(_ swipe: Swipe) {
        switch swipe {
        case .down: send(.swipeDown)
        case .up: send(.swipeUp)
        case .left, .right:
            // Swipes: media
            media.send(swipe == .left ? .next : .previous)
        }
    }
}
