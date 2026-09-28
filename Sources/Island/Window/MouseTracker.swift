import AppKit

/// Lets clicks pass through everywhere except the island's current shape, and reports hover changes.
@MainActor
final class MouseTracker {
    private let panel: NSPanel
    private let islandRect: () -> NSRect
    private let onInsideChange: (Bool) -> Void
    private let onClickOutside: () -> Void
    private var monitors: [Any] = []
    private(set) var isInside = false

    init(panel: NSPanel, islandRect: @escaping () -> NSRect,
         onInsideChange: @escaping (Bool) -> Void, onClickOutside: @escaping () -> Void) {
        self.panel = panel
        self.islandRect = islandRect
        self.onInsideChange = onInsideChange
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
        let inside = islandRect().contains(NSEvent.mouseLocation)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        if inside != isInside {
            isInside = inside
            onInsideChange(inside)
        }
    }
}
