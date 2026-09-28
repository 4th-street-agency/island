import Foundation

/// A damped spring stated the way both Framer Motion and SwiftUI's `interpolatingSpring` take it.
public struct SpringSpec: Equatable, Sendable {
    public var mass: Double
    public var stiffness: Double
    public var damping: Double
    public var delay: Double

    public init(mass: Double = 1, stiffness: Double, damping: Double, delay: Double = 0) {
        self.mass = mass
        self.stiffness = stiffness
        self.damping = damping
        self.delay = delay
    }

    /// Below 1 the spring overshoots once and settles; 1 is critically damped.
    public var dampingRatio: Double { damping / (2 * (stiffness * mass).squareRoot()) }

    /// Seconds until the oscillation envelope falls under 1% of the travel.
    public var settleTime: Double {
        let omega = (stiffness / mass).squareRoot()
        let zeta = dampingRatio
        return zeta >= 1 ? 6.6 / omega : 4.6 / (zeta * omega)
    }
}
