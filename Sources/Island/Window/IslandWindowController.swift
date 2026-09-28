import AppKit
import SwiftUI
import IslandCore

@MainActor
final class IslandWindowController {
    let panel = IslandPanel()
    private let model: AppModel
    private(set) var tracker: MouseTracker?
    private var scroll: ScrollGestureMonitor?
    private var dragWatcher: DragWatcher?
    private var observers: [NSObjectProtocol] = []

    init(model: AppModel) {
        self.model = model
        let host = FirstMouseHostingView(rootView: IslandRootView(model: model))
        host.frame = NSRect(origin: .zero, size: IslandMetrics.canvas)
        panel.contentView = host
        reposition()
        panel.orderFrontRegardless()

        tracker = MouseTracker(
            panel: panel,
            islandRect: { [weak self] in self?.islandScreenRect() ?? .zero },
            onInsideChange: { [weak model] inside in model?.pointerInside(inside) },
            onClickOutside: { [weak model] in
                guard let model, model.machine.isExpanded else { return }
                model.send(.escape)
            })
        scroll = ScrollGestureMonitor { [weak model] swipe in model?.handleSwipe(swipe) }

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyPrefs() } })
        applyPrefs()
        dragWatcher = DragWatcher(
            onChange: { [weak self] dragging in
                guard let self else { return }
                self.model.send(dragging ? .dragStarted : .dragEnded)
                // The pointer may have left while dragging; close if it did.
                if !dragging, self.tracker?.isInside != true { self.model.send(.pointerExited) }
            },
            onTick: { [weak self] in self?.tracker?.update() })
    }

    func reposition() {
        let screen = ScreenLocator.screen(for: Prefs.string(.display))
        model.updateMetrics(ScreenLocator.metrics(for: screen))
        let size = IslandMetrics.canvas
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func applyPrefs() {
        panel.sharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        reposition()
    }

    /// The island's target shape in screen coordinates (bottom-left origin), with a small slack.
    func islandScreenRect() -> NSRect {
        let r = model.metrics.frameInCanvas(for: model.shapeKind)
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -4, dy: -4)
    }
}
