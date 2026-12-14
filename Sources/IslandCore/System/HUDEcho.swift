import Foundation

/// Island set a level itself (a key the tap took, or a trackpad slide) and showed it. The CoreAudio listener and the
/// brightness poll then see that same change; these decide whether what they read is that echo, so one change shows
/// the HUD once.
public enum HUDEcho {
    /// A read volume this close to the one Island set is its echo.
    public static let volumeTolerance: Float = 0.002
    /// A read brightness this close to the one Island set, on the same display, is its echo.
    public static let brightnessTolerance: Float = 0.004

    /// Whether a change made at `at` is still within `window` of `now`. A change dated after `now` (the clock went
    /// back) is not recent.
    public static func isRecent(_ at: Date, now: Date, window: TimeInterval) -> Bool {
        let age = now.timeIntervalSince(at)
        return age >= 0 && age <= window
    }

    public static func isVolumeEcho(read: Float, muted: Bool, set: Float, setMuted: Bool) -> Bool {
        abs(read - set) < volumeTolerance && muted == setMuted
    }

    public static func isBrightnessEcho(read: Float, display: UInt32, set: Float, setDisplay: UInt32) -> Bool {
        display == setDisplay && abs(read - set) < brightnessTolerance
    }
}
