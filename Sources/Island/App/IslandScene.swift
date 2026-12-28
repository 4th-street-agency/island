import SwiftUI
import IslandCore

extension EnvironmentValues {
    /// The metrics of the screen an island window draws on (all displays, 2026-11-02). Nil outside an island window
    /// (the Settings previews), where views keep the model's own metrics.
    @Entry var islandMetrics: IslandMetrics? = nil
    /// The page is in the edge rail's 300 pt card, 272 pt of content (narrower than `MediaPage.singleColumnBelow`):
    /// rows give their main text the width and move the rest to a second line, and bars stack (stress test
    /// 2026-11-11). False in the panel.
    @Entry var narrowPage = false
    /// The island window or rail these views are in, for the permission card's keys (`PermissionArming`). Nil anywhere
    /// else, where they never answer.
    @Entry var islandWindow: ObjectIdentifier? = nil
}

/// What one island window draws (all displays, 2026-11-02): its screen's metrics, and the shape, primary activity,
/// child circle and scales that follow from the shared state on that screen. `AppModel` keeps the one state machine
/// and arbiter and fills every scene on each refresh; the active display's scene follows the machine, the others its
/// `passive` form.
@MainActor
final class IslandScene: ObservableObject {
    /// The display this island is on. A single island (every choice but All displays) moves with its choice.
    var displayID: CGDirectDisplayID
    /// The display the pointer is using: only its island hovers, presses and opens the panel.
    @Published private(set) var isActive = false
    @Published private(set) var metrics = IslandMetrics(menuBarHeight: 30)
    @Published private(set) var shapeKind: IslandShapeKind = .idle
    @Published private(set) var primary: LiveActivity?
    /// The child circle beside the island (spec 4.4): the next ongoing activity, nil while expanded or dragging.
    @Published private(set) var child: LiveActivity?
    /// The child circle's own hover and press scale, about its center.
    @Published private(set) var childScale: CGFloat = 1
    /// The circles on screen: the current child, plus any that are still merging back into the island.
    @Published private(set) var childSlots: [ChildSlot] = []
    @Published private(set) var interactionScale: CGFloat = 1
    @Published private(set) var contentKey = "idle"
    /// The collapsed shape the child last sat beside, so one merging back as the panel opens keeps its place.
    private var childBesideKind: IslandShapeKind = .compact
    private var childToken = 0

    init(displayID: CGDirectDisplayID) {
        self.displayID = displayID
    }

    func setActive(_ active: Bool) {
        if isActive != active { isActive = active }
    }

    /// The screen's metrics. Returns true when the style changed (notch or floating), which changes what may hold the
    /// pill (`LiveActivity.preferSideCircle`).
    func setMetrics(_ newMetrics: IslandMetrics) -> Bool {
        // The screen's metrics never know the peek on show; keep its measured width.
        var next = newMetrics
        next.peekContentWidth = metrics.peekContentWidth
        next.cardContentHeight = metrics.cardContentHeight
        guard next != metrics else { return false }
        let styleChanged = next.isNotchStyle != metrics.isNotchStyle
        metrics = next
        return styleChanged
    }

    /// Pink glow while an agent is waiting on the user.
    var glowHex: String? { primary?.kind == .agentWaiting && shapeKind != .expanded ? "#FF5FA2" : nil }

    /// Draws `newPrimary` and the child `candidate` as `machine` says; animates only when something visible changes.
    /// `cardHeight` gives the height a card needs at a width, nil for one of the usual height. Returns true when the
    /// shape, its height or the child's presence changed, so the hit area can follow.
    func show(primary newPrimary: LiveActivity?, child candidate: LiveActivity?, machine: IslandStateMachine,
              cardHeight: (CGFloat) -> CGFloat?) -> Bool {
        let oldKind = shapeKind
        let oldHeight = metrics.size(for: oldKind).height
        let hadChild = child != nil
        let newKind = machine.shapeKind(primary: newPrimary)
        let newKey = Self.contentKey(kind: newKind, primary: newPrimary)
        // The floating peek pill fits its text: measured here so the width springs with the shape change.
        let peekWidth = newKind == .peek ? newPrimary.map { PeekView.contentWidth(of: $0, metrics: metrics) } : nil
        // Likewise the card's height. Kept while another shape shows, so a card never shrinks as it leaves.
        let height = newKind == .captureCard ? cardHeight(metrics.size(for: .captureCard).width) : metrics.cardContentHeight
        if newKind != shapeKind || newKey != contentKey {
            let spring = newKind != shapeKind ? IslandMotion.spring(from: shapeKind, to: newKind) : IslandMotion.contentIn
            withAnimation(spring.animation) {
                if let peekWidth, peekWidth != metrics.peekContentWidth { metrics.peekContentWidth = peekWidth }
                if height != metrics.cardContentHeight { metrics.cardContentHeight = height }
                shapeKind = newKind
                primary = newPrimary
                contentKey = newKey
            }
        } else if newPrimary != primary || height != metrics.cardContentHeight {
            withAnimation(IslandMotion.contentIn.animation) {
                if height != metrics.cardContentHeight { metrics.cardContentHeight = height }
                if let peekWidth, peekWidth != metrics.peekContentWidth { metrics.peekContentWidth = peekWidth }
                primary = newPrimary
            }
        }
        // The child splits out of the island or merges back into it on its own spring; with the same id it only
        // updates (its ring, its artwork) in place.
        let newChild = machine.child(candidate)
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
        return shapeKind != oldKind || metrics.size(for: shapeKind).height != oldHeight || (child != nil) != hadChild
    }

    static func contentKey(kind: IslandShapeKind, primary: LiveActivity?) -> String {
        switch kind {
        case .idle: return "idle"
        case .expanded: return "expanded"
        case .dropZone: return "drop"
        default: return "\(kind.rawValue):\(primary?.id ?? "none")"
        }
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

    // MARK: Hover and press

    /// The child circle's hover and press scale. Reduce Motion skips the hover scale; the press still answers.
    func updateChildScale(hovering: Bool, pressed: Bool) {
        let target: CGFloat = pressed ? CGFloat(IslandMotion.pressScale)
            : hovering && !ReduceMotion.isOn ? CGFloat(IslandMotion.hoverScale) : 1
        guard target != childScale else { return }
        let spring = pressed ? IslandMotion.pressRelease
            : target > childScale ? IslandMotion.hoverIn : IslandMotion.hoverOut
        withAnimation(spring.animation) { childScale = target }
    }

    /// The island's hover and press scale. Only the active island is ever pressed or hovered.
    func updateScale(expanded: Bool, pressed: Bool, pointerOver: Bool) {
        let target: CGFloat
        if expanded || shapeKind == .captureCard { target = 1 }
        else if pressed { target = CGFloat(IslandMotion.pressScale) }
        // Beside a child the hover stops short of the circle (IslandMetrics.hoverScale). Reduce Motion skips it.
        else if pointerOver, !ReduceMotion.isOn {
            target = CGFloat(metrics.hoverScale(for: shapeKind, besideChild: child != nil))
        }
        else { target = 1 }
        guard target != interactionScale else { return }
        let spring: SpringSpec
        if pressed { spring = IslandMotion.pressRelease }
        else if target > interactionScale { spring = IslandMotion.hoverIn }
        else { spring = IslandMotion.hoverOut }
        withAnimation(spring.animation) { interactionScale = target }
    }
}
