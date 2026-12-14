import Foundation

/// Finger travel to a 0 to 1 level, continuous with no snapping.
public enum TrackpadLevel {
    /// The smallest change worth writing to the system.
    public static let applyStep = 0.002

    /// Pad height at the bottom of the range: finger positions below it read as level 0.
    public static let deadBand = 0.04

    /// The absolute level for a finger at `y` (0 bottom, 1 top): 0 at `deadBand` and below, 1 at `1 - deadBand` and
    /// above. Nil when `y` is not finite.
    public static func mapped(y: Double) -> Double? {
        guard y.isFinite else { return nil }
        let lo = deadBand, hi = 1 - deadBand
        return min(max((y - lo) / (hi - lo), 0), 1)
    }

    /// True when a level that rose to above 0 should lift the mute.
    public static func shouldUnmute(from previous: Double, to next: Double) -> Bool {
        next > 0 && next > previous
    }

    public static func level(start: Double, travel: Double, sensitivity: Double) -> Double {
        min(max(start + travel * sensitivity, 0), 1)
    }

    /// True for the first value, any change of a step or more, and a move onto exactly 0 or 1.
    public static func shouldApply(previous: Double?, next: Double) -> Bool {
        guard let previous else { return true }
        if abs(next - previous) >= applyStep { return true }
        return (next == 0 || next == 1) && next != previous
    }
}
