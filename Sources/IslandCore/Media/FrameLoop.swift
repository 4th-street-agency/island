import Foundation

/// Which frame of a looping video to show, for the accessory spins.
public enum FrameLoop {
    /// The frame `elapsed` seconds into a loop of `count` frames lasting `duration` seconds, always in `0..<count`;
    /// nil with no frames, no length, or a time that is not a number. A negative time counts back from the loop's end
    /// (2026-12-03: a paused Settings preview's start moved past its held time, and the index was -3).
    public static func index(elapsed: Double, duration: Double, count: Int) -> Int? {
        guard count > 0, duration > 0, elapsed.isFinite else { return nil }
        var position = elapsed.truncatingRemainder(dividingBy: duration)
        if position < 0 { position += duration }
        return min(count - 1, max(0, Int(position / duration * Double(count))))
    }
}
