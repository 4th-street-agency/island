import Foundation

/// Finger travel to a 0 to 1 level, continuous with no snapping.
public enum TrackpadLevel {
    /// The smallest change worth writing to the system.
    public static let applyStep = 0.002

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
