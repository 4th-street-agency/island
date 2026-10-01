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

    /// Where the spring is `t` seconds into a move from 0 to 1, starting at rest (no delay). Used to tune the child
    /// circle's split by its timing.
    public func value(at t: Double) -> Double {
        guard t > 0 else { return 0 }
        let omega = (stiffness / mass).squareRoot()
        let zeta = dampingRatio
        if zeta < 1 {
            let damped = omega * (1 - zeta * zeta).squareRoot()
            return 1 - exp(-zeta * omega * t) * (cos(damped * t) + zeta * omega / damped * sin(damped * t))
        }
        if zeta == 1 { return 1 - exp(-omega * t) * (1 + omega * t) }
        let root = (zeta * zeta - 1).squareRoot()
        let fast = -omega * (zeta - root), slow = -omega * (zeta + root)
        return 1 + (slow * exp(fast * t) - fast * exp(slow * t)) / (fast - slow)
    }

    /// Seconds until the oscillation envelope falls under 1% of the travel.
    public var settleTime: Double {
        let omega = (stiffness / mass).squareRoot()
        let zeta = dampingRatio
        return zeta >= 1 ? 6.6 / omega : 4.6 / (zeta * omega)
    }
}
