import AppKit
import IslandCore

/// Turns one trackpad gesture over the island into at most one swipe.
@MainActor
final class ScrollGestureMonitor {
    private var monitor: Any?
    private var dx = 0.0
    private var dy = 0.0
    private var fired = false

    init(onSwipe: @escaping (Swipe) -> Void) {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.hasPreciseScrollingDeltas else { return }
                if event.phase == .began {
                    self.dx = 0
                    self.dy = 0
                    self.fired = false
                }
                guard event.momentumPhase == [] else { return }
                self.dx += event.scrollingDeltaX
                self.dy += event.scrollingDeltaY
                if !self.fired, let swipe = SwipeClassifier.classify(
                    dx: self.dx, dy: self.dy, directionInverted: event.isDirectionInvertedFromDevice) {
                    self.fired = true
                    onSwipe(swipe)
                }
            }
            return event
        }
    }
}
