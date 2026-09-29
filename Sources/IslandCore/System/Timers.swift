import Foundation

/// A countdown that can be paused, resumed and extended.
///
/// Running, it counts against `startedAt + duration`. Paused, it holds the time left in `pausedRemaining`, so
/// every reading is frozen until `resume`. `duration` is the total length including any extension, so
/// `progress` stays 0...1 whichever way the timer got there.
public struct CountdownTimer: Equatable, Sendable {
    public private(set) var startedAt: Date
    public private(set) var duration: TimeInterval
    private var pausedRemaining: TimeInterval?

    public init(startedAt: Date, duration: TimeInterval) {
        self.startedAt = startedAt
        self.duration = duration
    }

    public var isPaused: Bool { pausedRemaining != nil }

    /// When it will finish if left running. nil while paused: a paused timer has no end time.
    public var endsAt: Date? {
        pausedRemaining == nil ? startedAt.addingTimeInterval(duration) : nil
    }

    public func remaining(at now: Date) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        return max(0, startedAt.addingTimeInterval(duration).timeIntervalSince(now))
    }

    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, 1 - remaining(at: now) / duration))
    }

    public func isFinished(at now: Date) -> Bool {
        remaining(at: now) <= 0
    }

    /// Freezes the time left. Does nothing when already paused.
    public mutating func pause(at now: Date) {
        guard pausedRemaining == nil else { return }
        pausedRemaining = remaining(at: now)
    }

    /// Carries on from the frozen time left. Does nothing when not paused.
    public mutating func resume(at now: Date) {
        guard let frozen = pausedRemaining else { return }
        startedAt = now.addingTimeInterval(frozen - duration)
        pausedRemaining = nil
    }

    /// Adds time to what is left, running or paused.
    public mutating func extend(by seconds: TimeInterval) {
        duration += seconds
        if let frozen = pausedRemaining { pausedRemaining = frozen + seconds }
    }
}

/// Pure math for the Timer tab's minute ruler: 60 equal cells, one per minute, 1 at the left edge.
public enum TimerDial {
    public static let minutes = 1...60

    /// The minute whose cell contains `x`, snapped to whole minutes and clamped to 1...60.
    public static func minute(atX x: Double, width: Double) -> Int {
        guard width > 0 else { return minutes.lowerBound }
        let cell = Int((x / (width / Double(minutes.upperBound))).rounded(.down)) + 1
        return min(minutes.upperBound, max(minutes.lowerBound, cell))
    }

    /// The horizontal center of a minute's cell, so drawing and hit testing agree.
    public static func centerX(ofMinute minute: Int, width: Double) -> Double {
        (Double(minute) - 0.5) * width / Double(minutes.upperBound)
    }

    /// The minutes passed over moving from one to another, in travel order, excluding the start and including the
    /// end. One light haptic tap per element.
    public static func minutesCrossed(from: Int, to: Int) -> [Int] {
        if to > from { return Array((from + 1)...to) }
        if to < from { return Array((to..<from).reversed()) }
        return []
    }

    /// Whole minutes gained from scroll `delta` on top of a carried `accumulated` distance, and what is left over.
    public static func scrollStep(accumulated: Double, delta: Double, pointsPerMinute: Double) -> (minutes: Int, remainder: Double) {
        guard pointsPerMinute > 0 else { return (0, 0) }
        let total = accumulated + delta
        let whole = (total / pointsPerMinute).rounded(.towardZero)
        return (Int(whole), total - whole * pointsPerMinute)
    }

    /// How many minute ticks stay lit for a time left: whole minutes rounded up, capped at the ruler's 60.
    public static func litMinutes(remaining: TimeInterval) -> Int {
        min(minutes.upperBound, max(0, Int((remaining / 60).rounded(.up))))
    }
}

/// The focus bump on the dial: at rest every tick has the same short `base` height; while the dial is dragged or
/// scrolled the tick under the marker grows to `full` and its neighbours taper down on both sides like a bell.
/// `amount` (0...1) is how far the bump has grown in; the view springs it up when motion starts and back to 0
/// when it stops. `distance` is in ticks from the marker and may be fractional, so the bump can glide.
public enum TimerBump {
    /// Standard deviation of the bell, in ticks. About 8 to 10 ticks each side visibly taper.
    public static let sigma = 4.0

    public static func height(base: Double, full: Double, amount: Double, distance: Double) -> Double {
        let amount = min(1, max(0, amount))
        return base + (full - base) * amount * exp(-(distance * distance) / (2 * sigma * sigma))
    }

    /// The height of dial tick `tick` (minute 1...60) when the bump is centred on minute `center`. The tick's
    /// minute and the centre share one index base, so the tallest tick is the one whose minute equals `center`.
    public static func height(base: Double, full: Double, amount: Double, tick: Int, center: Double) -> Double {
        height(base: base, full: full, amount: amount, distance: Double(tick) - center)
    }
}

public enum KeepAwakeDuration: CaseIterable, Equatable, Sendable {
    case fifteenMinutes, oneHour, twoHours, untilStopped

    public var seconds: TimeInterval? {
        switch self {
        case .fifteenMinutes: return 900
        case .oneHour: return 3600
        case .twoHours: return 7200
        case .untilStopped: return nil
        }
    }

    public var title: String {
        switch self {
        case .fifteenMinutes: return "15 minutes"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .untilStopped: return "Until I stop it"
        }
    }
}
