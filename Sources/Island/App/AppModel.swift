import SwiftUI
import IslandCore

/// Owns the island's state: which activity wins, which shape to draw, and how to animate between them.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var metrics = IslandMetrics(menuBarHeight: 30)
    @Published private(set) var shapeKind: IslandShapeKind = .idle
    @Published private(set) var primary: LiveActivity?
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
    /// CPU and memory for the Now Playing glance card; samples only while that tab is open.
    let stats = SystemStatsSampler()
    private var arbiter = ActivityArbiter()
    private var features: [IslandFeature] = []
    private var ticker: Timer?
    private var hoverWork: DispatchWorkItem?
    private var exitWork: DispatchWorkItem?
    private var isPressed = false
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
        breaks.frontmostIsFullScreen = { [weak self] in self?.frontmostIsFullScreen ?? false }
        tray.collapseIsland = { [weak self] in
            guard let self, self.machine.isExpanded else { return }
            self.send(.escape)
        }
        agents.onWorkingChange = { [weak self] working in
            guard let self, self.agentsWorking != working else { return }
            self.agentsWorking = working
        }
    }

    var usesGlass: Bool { shapeKind == .expanded && Prefs.bool(.glassPanel) }
    var showsOutline: Bool { Prefs.bool(.contrastOutline) }
    /// Pink glow while an agent is waiting on Isaac.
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
            MainActor.assumeIsolated {
                guard let self else { return }
                self.reloadPrefs()
                for feature in self.features { feature.syncWithPrefs() }
            }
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

    func reloadPrefs() {
        machine.expandOnHover = Prefs.bool(.expandOnHover)
        objectWillChange.send()
    }

    func updateMetrics(_ newMetrics: IslandMetrics) {
        if newMetrics != metrics { metrics = newMetrics }
    }

    func apply(_ update: ActivityUpdate) {
        arbiter.apply(update)
        refresh()
    }

    func send(_ input: IslandInput) {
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
        for input in inputs { next.handle(input, primary: primary) }
        machine = next
        stats.setActive(machine.isExpanded && machine.selectedTab == .media)
        refresh()
        if machine.isExpanded != wasExpanded {
            // A click or a swipe down (also what the menu bar item and debug URLs send) is explicit intent;
            // opening on hover is not, so a hover-opened panel never takes the keyboard.
            onExpandedChange?(machine.isExpanded, inputs.contains(.click) || inputs.contains(.swipeDown))
        }
    }

    /// Set by the window controller: the panel takes the keyboard (for Escape) only when opened on purpose,
    /// and gives it back as soon as it closes. Arguments: expanded, opened by explicit intent.
    var onExpandedChange: ((Bool, Bool) -> Void)?

    /// Recomputes the winning activity and shape; animates only when something visible changes.
    func refresh(now: Date = Date()) {
        arbiter.prune(now: now)
        let newPrimary = arbiter.primary(now: now)
        let newKind = machine.shapeKind(primary: newPrimary)
        let newKey = Self.contentKey(kind: newKind, primary: newPrimary)
        if newKind != shapeKind || newKey != contentKey {
            let spring = newKind != shapeKind ? IslandMotion.spring(from: shapeKind, to: newKind) : IslandMotion.contentIn
            withAnimation(spring.animation) {
                shapeKind = newKind
                primary = newPrimary
                contentKey = newKey
            }
        } else if newPrimary != primary {
            primary = newPrimary
        }
        updateScale()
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
        hoverWork?.cancel()
        exitWork?.cancel()
        let delay = inside ? Prefs.double(.hoverDelay) : (machine.isExpanded ? 0.35 : 0)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.send(inside ? .pointerEntered : .pointerExited) }
        }
        if inside { hoverWork = work } else { exitWork = work }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func setPressed(_ pressed: Bool) {
        isPressed = pressed
        updateScale()
    }

    private func updateScale() {
        let target: CGFloat
        if machine.isExpanded { target = 1 }
        else if isPressed { target = CGFloat(IslandMotion.pressScale) }
        else if machine.isHovering { target = CGFloat(IslandMotion.hoverScale) }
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
