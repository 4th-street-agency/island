import SwiftUI
import IslandCore

/// Owns the island's state: which activity wins, which shape to draw, and how to animate between them.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var metrics = IslandMetrics(menuBarHeight: 30)
    @Published private(set) var shapeKind: IslandShapeKind = .idle
    @Published private(set) var primary: LiveActivity?
    /// The child circle beside the island (spec 4.4): the next ongoing activity, nil while expanded or dragging.
    @Published private(set) var child: LiveActivity?
    /// The child circle's own hover and press scale, about its center.
    @Published private(set) var childScale: CGFloat = 1
    /// The circles on screen: the current child, plus any that are still merging back into the island.
    @Published private(set) var childSlots: [ChildSlot] = []
    @Published private(set) var machine = IslandStateMachine()
    @Published private(set) var interactionScale: CGFloat = 1
    @Published private(set) var contentKey = "idle"
    @Published var agentsWorking = false
    @Published var isUserHidden = false {
        didSet { if isUserHidden != oldValue { hiddenChanged() } }
    }
    /// Whether the frontmost app fills any screen, kept by `FullScreenWatcher`. Screen breaks pause for it.
    var frontmostIsFullScreen = false
    @Published var isHiddenForFullScreen = false {
        didSet { if isHiddenForFullScreen != oldValue { hiddenChanged() } }
    }
    /// True while the island is faded out; it then takes no hover or clicks, so nothing invisible eats them.
    var isHidden: Bool { isUserHidden || isHiddenForFullScreen }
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
    let power: PowerFeature
    let accessories: AccessoryFeature
    let welcome: WelcomeFeature
    let utilities: UtilitiesFeature
    let breaks: BreaksFeature
    let capture: CaptureFeature
    let annotate: AnnotateFeature
    /// CPU and memory for the Now Playing glance card; samples only while that tab is open.
    let stats = SystemStatsSampler()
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
    /// The collapsed shape the child last sat beside, so one merging back as the panel opens keeps its place.
    private var childBesideKind: IslandShapeKind = .compact
    private var childToken = 0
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
        tray.collapseIsland = { [weak self] in
            guard let self, self.machine.isExpanded else { return }
            self.send(.escape)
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
    /// Pink glow while an agent is waiting on the user.
    var glowHex: String? { primary?.kind == .agentWaiting && shapeKind != .expanded ? "#FF5FA2" : nil }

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
            if machine.selectedTab != .tray { tray.clearSelection() }
            stats.setActive(machine.isExpanded && machine.selectedTab == .media)
        }
        objectWillChange.send()
    }

    /// The switches in Settings > General > Features that are on: the panel's tabs and header icons and the
    /// Settings sidebar follow them.
    private(set) var enabledFeatures = Set(FeatureSwitch.allCases)

    var visibleTabBarTabs: [PanelTab] { PanelTab.tabBarCases.filter { !machine.hiddenTabs.contains($0) } }

    func updateMetrics(_ newMetrics: IslandMetrics) {
        // The screen's metrics never know the peek on show; keep its measured width.
        var next = newMetrics
        next.peekContentWidth = metrics.peekContentWidth
        guard next != metrics else { return }
        let styleChanged = next.isNotchStyle != metrics.isNotchStyle
        metrics = next
        // Moving between a notched and a floating display changes what may hold the pill.
        if styleChanged { refresh() }
    }

    func apply(_ update: ActivityUpdate) {
        arbiter.apply(update)
        refresh()
    }

    func send(_ input: IslandInput) {
        // A click on the recording's countdown cancels it; on the recording's pill, opens its controls (the controls
        // card's own buttons take their clicks).
        if input == .click, !machine.isExpanded, primary?.id == RecordingFlow.activityID, primary?.presentation != .card {
            if capture.recording.isRecording { capture.recording.showControls(true) } else { capture.recording.stop() }
            return
        }
        // A click on the capture countdown cancels it.
        if input == .click, !machine.isExpanded, primary?.id == CaptureFeature.timerID {
            capture.cancelTimer()
            return
        }
        // The "Allow Screen Recording" peek opens the Screen Recording pane instead of the panel.
        if input == .click, !machine.isExpanded, primary?.id == CaptureFeature.permissionID {
            capture.openPrivacy()
            return
        }
        // One click on a waiting agent jumps straight to its app instead of opening the panel.
        if input == .click, !machine.isExpanded, let current = primary, current.kind == .agentWaiting,
           agents.focus(activityID: current.id) {
            return
        }
        send([input])
    }

    /// Applies several inputs as one state update. Mutating a local copy and publishing it once, instead of
    /// mutating `machine` per input, keeps SwiftUI from ever observing an intermediate value: for example
    /// `.swipeDown` briefly selecting the primary activity's tab before a following `.selectTab` overrides it.
    /// Debug URLs (open, then select a specific tab) rely on this. With a per-input publish, the render pass
    /// that follows the Apple Event can land between the two publishes and commit that intermediate tab to
    /// screen with nothing after it to correct it.
    func send(_ inputs: [IslandInput]) {
        guard !inputs.isEmpty else { return }
        let wasExpanded = machine.isExpanded
        var next = machine
        for input in inputs { next.handle(input, primary: inputPrimary) }
        machine = next
        // The tray's selection and open stacks last only while the Tray tab is open.
        if !machine.isExpanded || machine.selectedTab != .tray {
            tray.clearSelection()
            if !machine.isExpanded, !tray.openStacks.isEmpty { tray.openStacks = [] }
        }
        stats.setActive(machine.isExpanded && machine.selectedTab == .media)
        refresh()
        if machine.isExpanded != wasExpanded {
            // A click (on the island or its child) or a swipe down (also what the menu bar item and debug URLs send)
            // is explicit intent; opening on hover is not, so a hover-opened panel takes the keyboard only once it is
            // clicked or the tray has a selection (`IslandWindowController`).
            let explicit = inputs.contains { input in
                if case .clickChild = input { return true }
                return input == .click || input == .swipeDown
            }
            onExpandedChange?(machine.isExpanded, explicit)
        }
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

    /// Recomputes the winning activity and shape; animates only when something visible changes.
    func refresh(now: Date = Date()) {
        let oldKind = shapeKind
        let hadChild = child != nil
        defer { if shapeKind != oldKind || (child != nil) != hadChild { onShapeChange?() } }
        arbiter.prune(now: now)
        // In notch style the break live activity keeps to the side circle (`LiveActivity.preferSideCircle`).
        let notchStyle = metrics.isNotchStyle
        let newPrimary = arbiter.primary(now: now, notchStyle: notchStyle)
        let newKind = machine.shapeKind(primary: newPrimary)
        let newKey = Self.contentKey(kind: newKind, primary: newPrimary)
        // The floating peek pill fits its text: measured here so the width springs with the shape change.
        let peekWidth = newKind == .peek ? newPrimary.map { PeekView.contentWidth(of: $0, metrics: metrics) } : nil
        if newKind != shapeKind || newKey != contentKey {
            let spring = newKind != shapeKind ? IslandMotion.spring(from: shapeKind, to: newKind) : IslandMotion.contentIn
            withAnimation(spring.animation) {
                if let peekWidth, peekWidth != metrics.peekContentWidth { metrics.peekContentWidth = peekWidth }
                shapeKind = newKind
                primary = newPrimary
                contentKey = newKey
            }
        } else if newPrimary != primary {
            withAnimation(IslandMotion.contentIn.animation) {
                if let peekWidth, peekWidth != metrics.peekContentWidth { metrics.peekContentWidth = peekWidth }
                primary = newPrimary
            }
        }
        // The child splits out of the island or merges back into it on its own spring; with the same id it only
        // updates (its ring, its artwork) in place.
        let newChild = machine.child(arbiter.child(now: now, notchStyle: notchStyle))
        if newChild?.id != child?.id {
            let old = child
            child = newChild
            childChanged(from: old, to: newChild)
        } else if let newChild, newChild != child {
            child = newChild
            if let index = childSlots.firstIndex(where: { $0.id == newChild.id && $0.leavingInto == nil }) {
                childSlots[index].activity = newChild
            }
        }
        if child != nil, metrics.childFrameInCanvas(for: shapeKind) != nil { childBesideKind = shapeKind }
        updateScale()
    }

    // MARK: Child circle
    struct ChildSlot: Identifiable, Equatable {
        let id: String
        var activity: LiveActivity
        /// 0 is merged into the island, 1 split out into its circle (`IslandMetrics.childFrame(for:split:)`).
        var split: CGFloat
        /// Set while it merges back: the shape it merges into.
        var leavingInto: IslandShapeKind?
        var token = 0
    }

    /// The shape a slot is placed beside: its own while it merges back, else the island's current one.
    func placementKind(for slot: ChildSlot) -> IslandShapeKind {
        slot.leavingInto ?? (metrics.childFrameInCanvas(for: shapeKind) != nil ? shapeKind : childBesideKind)
    }

    /// The old child merges back into the island and the new one splits out of it, each on its own spring
    /// (`IslandMotion.childSpring`), so a swap animates both. A new circle is first committed at split 0, hidden under
    /// the island, and springs out on the next frame; one that merged back is dropped once its spring completes.
    private func childChanged(from old: LiveActivity?, to new: LiveActivity?) {
        if old != nil, new == nil { childHovering = false; childPressed = false; updateChildScale() }
        if let old, let index = childSlots.firstIndex(where: { $0.id == old.id && $0.leavingInto == nil }) {
            childToken += 1
            let token = childToken
            childSlots[index].leavingInto = childBesideKind
            childSlots[index].token = token
            withAnimation(IslandMotion.childSpring(from: old.id, to: nil).animation, completionCriteria: .logicallyComplete) {
                childSlots[index].split = 0
            } completion: { [weak self] in
                MainActor.assumeIsolated { self?.childSlots.removeAll { $0.token == token && $0.leavingInto != nil } }
            }
            // The completion can be missed (nothing to animate, or no frame drawn meanwhile), which left the merged
            // circle behind the island at the width of the shape it merged into (Isaac 2026-10-05: the island looked
            // too wide for its content). The merge settles in about 0.5 s; drop it by then whatever happens.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                MainActor.assumeIsolated { self?.childSlots.removeAll { $0.token == token && $0.leavingInto != nil } }
            }
        }
        guard let new else { return }
        let spring = IslandMotion.childSpring(from: old?.id, to: new.id)
        if let index = childSlots.firstIndex(where: { $0.id == new.id }) {
            // Still merging back: it turns round and splits out again from where it is.
            childSlots[index].leavingInto = nil
            childSlots[index].activity = new
            withAnimation(spring.animation) { childSlots[index].split = 1 }
            return
        }
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { childSlots.append(ChildSlot(id: new.id, activity: new, split: 0)) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let index = self.childSlots.firstIndex(where: { $0.id == new.id && $0.leavingInto == nil })
                else { return }
                withAnimation(spring.animation) { self.childSlots[index].split = 1 }
            }
        }
    }

    /// The panel holds open while the Tray tab has a selection. When the hold ends with the pointer already outside
    /// (Done, or the last selected item removed), the panel closes as if the pointer had just left.
    func syncTrayHold() {
        let hold = machine.isExpanded && machine.selectedTab == .tray && !tray.selection.isEmpty
        // A selection is for the keyboard too (Escape, Command-A, Command-C), even in a panel opened on hover.
        if hold { onWantsKeyboard?() }
        guard hold != machine.holdsOpen else { return }
        var next = machine
        next.holdsOpen = hold
        machine = next
        if !hold, machine.isExpanded, !machine.isHovering { send(.pointerExited) }
    }

    static func contentKey(kind: IslandShapeKind, primary: LiveActivity?) -> String {
        switch kind {
        case .idle: return "idle"
        case .expanded: return "expanded"
        case .dropZone: return "drop"
        default: return "\(kind.rawValue):\(primary?.id ?? "none")"
        }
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

    private func updateChildScale() {
        // Reduce Motion skips the hover scale; the press still answers.
        let target: CGFloat = childPressed ? CGFloat(IslandMotion.pressScale)
            : childHovering && !ReduceMotion.isOn ? CGFloat(IslandMotion.hoverScale) : 1
        guard target != childScale else { return }
        let spring = childPressed ? IslandMotion.pressRelease
            : target > childScale ? IslandMotion.hoverIn : IslandMotion.hoverOut
        withAnimation(spring.animation) { childScale = target }
    }

    func setPressed(_ pressed: Bool) {
        isPressed = pressed
        updateScale()
    }

    private func updateScale() {
        let target: CGFloat
        if machine.isExpanded || shapeKind == .captureCard { target = 1 }
        else if isPressed { target = CGFloat(IslandMotion.pressScale) }
        // Beside a child the hover stops short of the circle (IslandMetrics.hoverScale). Reduce Motion skips it.
        else if pointerOver, !ReduceMotion.isOn {
            target = CGFloat(metrics.hoverScale(for: shapeKind, besideChild: child != nil))
        }
        else { target = 1 }
        guard target != interactionScale else { return }
        let spring: SpringSpec
        if isPressed { spring = IslandMotion.pressRelease }
        else if target > interactionScale { spring = IslandMotion.hoverIn }
        else { spring = IslandMotion.hoverOut }
        withAnimation(spring.animation) { interactionScale = target }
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
