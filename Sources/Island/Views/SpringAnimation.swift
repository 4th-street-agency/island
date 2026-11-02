import AppKit
import SwiftUI
import IslandCore

extension SpringSpec {
    /// The spring, or with Reduce Motion on a short ease with no overshoot (`IslandMotion.reducedMotionDuration`).
    var animation: Animation {
        if ReduceMotion.isOn { return Animation.easeInOut(duration: IslandMotion.reducedMotionDuration).delay(delay) }
        return Animation.interpolatingSpring(mass: mass, stiffness: stiffness, damping: damping, initialVelocity: 0)
            .delay(delay)
    }
}

/// System Settings > Accessibility > Display > Reduce motion, read where an animation is made, so a change applies
/// to the next one. Views can use the `accessibilityReduceMotion` environment value instead.
enum ReduceMotion {
    static var isOn: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
}
