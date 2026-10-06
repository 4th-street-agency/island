import AppKit
import IslandCore

/// Notices a drag in progress anywhere on screen by polling the drag pasteboard while the mouse is down.
/// Polling (10 Hz, only touching the pasteboard while a button is held) works even when drag sessions
/// swallow the mouse events a monitor would see.
@MainActor
final class DragWatcher {
    private var timer: Timer?
    private var wasDown = false
    private var countAtMouseDown = 0
    private(set) var isDragging = false
    private let onChange: (Bool) -> Void
    private let onTick: () -> Void
    /// A drag that started in Island itself (the capture card's thumbnail) is never one to offer the tray for.
    private let ignores: () -> Bool

    init(onChange: @escaping (Bool) -> Void, onTick: @escaping () -> Void, ignores: @escaping () -> Bool = { false }) {
        self.onChange = onChange
        self.onTick = onTick
        self.ignores = ignores
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    private func poll() {
        let down = NSEvent.pressedMouseButtons & 1 != 0
        defer { wasDown = down }
        guard down else {
            if isDragging {
                isDragging = false
                onChange(false)
            }
            return
        }
        let pasteboard = NSPasteboard(name: .drag)
        if !wasDown { countAtMouseDown = pasteboard.changeCount }
        if !isDragging, !ignores(), Prefs.on(.dropWhileDragging, .tray), pasteboard.changeCount != countAtMouseDown,
           Self.hasDroppableContent(pasteboard) {
            isDragging = true
            onChange(true)
        }
        if isDragging { onTick() }
    }

    static func hasDroppableContent(_ pasteboard: NSPasteboard) -> Bool {
        let types = pasteboard.types ?? []
        return types.contains(.fileURL) || types.contains(.URL) || types.contains(.png)
            || types.contains(.tiff) || types.contains(.string)
    }
}
