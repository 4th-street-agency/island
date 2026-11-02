import AppKit

/// Which part of the island the pointer is over: the island itself, or its child circle (spec 4.4).
enum IslandHover: Equatable {
    case none, island, child
}

/// Lets clicks pass through everywhere except each island's current shape and its child circle, and reports hover
/// changes between them, with the display of the island the pointer is over. One tracker covers every island window
/// (all displays, 2026-11-02), so leaving one island and entering another is always reported in that order.
@MainActor
final class MouseTracker {
    /// One island window: its panel, and what a screen point is over in it.
    struct Target {
        let display: CGDirectDisplayID
        let panel: NSPanel
        let hitTest: (NSPoint) -> IslandHover
    }

    private let targets: () -> [Target]
    private let onHoverChange: (IslandHover, CGDirectDisplayID?) -> Void
    private let onClickOutside: () -> Void
    private var monitors: [Any] = []
    private(set) var hover = IslandHover.none
    /// The display of the island the pointer is over; nil when it is over none.
    private(set) var hoverDisplay: CGDirectDisplayID?
    var isInside: Bool { hover != .none }

    init(targets: @escaping () -> [Target], onHoverChange: @escaping (IslandHover, CGDirectDisplayID?) -> Void,
         onClickOutside: @escaping () -> Void) {
        self.targets = targets
        self.onHoverChange = onHoverChange
        self.onClickOutside = onClickOutside
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.update() }
            return event
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown, handler: { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isInside else { return }
                self.onClickOutside()
            }
        }) { monitors.append(m) }
    }

    func update() {
        let point = NSEvent.mouseLocation
        var current = IslandHover.none
        var display: CGDirectDisplayID?
        for target in targets() {
            // The islands never overlap; the first one under the pointer takes it.
            let hit = current == .none ? target.hitTest(point) : .none
            let inside = hit != .none
            if target.panel.ignoresMouseEvents == inside { target.panel.ignoresMouseEvents = !inside }
            if inside {
                current = hit
                display = target.display
            }
        }
        guard current != hover || display != hoverDisplay else { return }
        // Straight from one island to another: it left the first before it reached the second.
        if hover != .none, current != .none, display != hoverDisplay {
            hover = .none
            hoverDisplay = nil
            onHoverChange(.none, nil)
        }
        hover = current
        hoverDisplay = display
        onHoverChange(current, display)
    }
}
