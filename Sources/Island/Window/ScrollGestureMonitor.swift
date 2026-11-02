import AppKit
import IslandCore

/// Turns one trackpad gesture over the island into at most one swipe.
///
/// Only gestures inside the island panel count; the Settings window and any other Island window scroll
/// normally. While the panel is open its own lists scroll too: horizontal swipes are ignored (the tray's
/// card strip scrolls sideways) and a swipe up closes the panel only when `closeAllowed` says the gesture
/// began somewhere that does not scroll.
@MainActor
final class ScrollGestureMonitor {
    private var monitor: Any?
    private var dx = 0.0
    private var dy = 0.0
    private var fired = false
    private var closeAllowedForGesture = true

    init(panel: NSWindow, isExpanded: @escaping () -> Bool, closeAllowed: @escaping (NSEvent) -> Bool,
         onSwipe: @escaping (Swipe) -> Void) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self, weak panel] event in
            MainActor.assumeIsolated {
                guard let self, let panel, event.window === panel, event.hasPreciseScrollingDeltas else { return }
                if event.phase == .began {
                    self.dx = 0
                    self.dy = 0
                    self.fired = false
                    self.closeAllowedForGesture = isExpanded() ? closeAllowed(event) : true
                }
                guard event.momentumPhase == [] else { return }
                self.dx += event.scrollingDeltaX
                self.dy += event.scrollingDeltaY
                guard !self.fired, let swipe = SwipeClassifier.classify(
                    dx: self.dx, dy: self.dy, directionInverted: event.isDirectionInvertedFromDevice) else { return }
                self.fired = true
                if isExpanded() {
                    guard swipe == .up, self.closeAllowedForGesture else { return }
                }
                onSwipe(swipe)
            }
            return event
        }
    }

    /// Ends the monitor, for an island window that goes away with its display.
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
