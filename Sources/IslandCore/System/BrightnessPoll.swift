import Foundation

/// Decides whether a polled brightness change is worth a HUD. Auto brightness drifts a percent at a time and
/// must stay quiet; a key press or a real jump should show.
public enum BrightnessPoll {
    /// A change smaller than this is rounding noise.
    public static let noise: Float = 0.004
    /// A change this big in one poll shows even without a key press.
    public static let jump: Float = 0.05
    /// How long after a brightness key press a polled change still counts as the key's doing.
    public static let keyWindow: TimeInterval = 1

    public static func shouldShow(from previous: Float, to current: Float, secondsSinceKeyPress: TimeInterval?) -> Bool {
        let delta = abs(current - previous)
        guard delta > noise else { return false }
        if let secondsSinceKeyPress, secondsSinceKeyPress <= keyWindow { return true }
        return delta >= jump - 0.0001
    }
}
