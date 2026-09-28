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
        scroll = ScrollGestureMonitor(
            panel: panel,
            isExpanded: { [weak model] in model?.machine.isExpanded ?? false },
            closeAllowed: { [weak self] event in self?.swipeUpMayClose(at: event) ?? false },
            onSwipe: { [weak model] swipe in model?.handleSwipe(swipe) })

        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applyPrefs() } })
        observers.append(NotificationCenter.default.addObserver(
            forName: .islandForceNotchChanged, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reposition() } })
        applyPrefs()
        model.onHiddenChange = { [weak self] in self?.tracker?.update() }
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
        var metrics = ScreenLocator.metrics(for: screen)
        // Debug simulation only (island://debug?forceNotch=on|off); real screens are never overridden.
        if let forced = model.notchOverride { metrics.notch = forced }
        model.updateMetrics(metrics)
        let size = IslandMetrics.canvas
        let frame = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    func applyPrefs() {
        panel.sharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        reposition()
    }

    /// A swipe up closes the open panel when it starts in the header strip, or anywhere that is not one of
    /// the panel's scrolling lists (Clipboard, Agents, the tray's card strip), which must scroll instead.
    private func swipeUpMayClose(at event: NSEvent) -> Bool {
        let point = event.locationInWindow
        if model.metrics.isInPanelHeader(CGPoint(x: point.x, y: panel.frame.height - point.y)) { return true }
        var view = panel.contentView?.hitTest(point)
        while let current = view {
            if current is NSScrollView { return false }
            view = current.superview
        }
        return true
    }

    /// The island's target shape in screen coordinates (bottom-left origin), with a small slack.
    /// In notch style the top corners flare outward beyond the shape's own frame, so the horizontal
    /// slack grows to at least the flare, keeping the hit area over the whole visible shape.
    /// Empty while the island is hidden, so the panel lets every click and hover through.
    func islandScreenRect() -> NSRect {
        guard !model.isHidden else { return .zero }
        let r = model.metrics.frameInCanvas(for: model.shapeKind)
        let horizontalSlack = max(4, model.metrics.corners(for: model.shapeKind).topFlare)
        let p = panel.frame
        return NSRect(x: p.minX + r.minX, y: p.maxY - r.maxY, width: r.width, height: r.height)
            .insetBy(dx: -horizontalSlack, dy: -4)
    }
}
