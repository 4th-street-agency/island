import SwiftUI
import IslandCore

extension SpringSpec {
    var animation: Animation {
        Animation.interpolatingSpring(mass: mass, stiffness: stiffness, damping: damping, initialVelocity: 0)
            .delay(delay)
    }
}
