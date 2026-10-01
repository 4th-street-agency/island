import AppKit

/// Which part of the island the pointer is over: the island itself, or its child circle (spec 4.4).
enum IslandHover: Equatable {
    case none, island, child
}

/// Lets clicks pass through everywhere except the island's current shape and its child circle, and reports hover
/// changes between them.
@MainActor
final class MouseTracker {
    private let panel: NSPanel
    private let hitTest: (NSPoint) -> IslandHover
    private let onHoverChange: (IslandHover) -> Void
    private let onClickOutside: () -> Void
    private var monitors: [Any] = []
    private(set) var hover = IslandHover.none
    var isInside: Bool { hover != .none }

    init(panel: NSPanel, hitTest: @escaping (NSPoint) -> IslandHover,
         onHoverChange: @escaping (IslandHover) -> Void, onClickOutside: @escaping () -> Void) {
        self.panel = panel
        self.hitTest = hitTest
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
        let current = hitTest(NSEvent.mouseLocation)
        let inside = current != .none
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if current != hover {
            hover = current
            onHoverChange(current)
        }
    }
}
