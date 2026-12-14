import Foundation

/// Limits overlay updates to one per `interval`, holding the latest level in between so it is never lost. Pure: the
/// caller passes the clock.
public struct TrackpadOSDThrottle: Equatable, Sendable {
    public static let interval: TimeInterval = 1.0 / 30

    /// Float slack, so a time that is one interval later in exact terms counts as due.
    private static let slack = 1e-9

    private var lastShown: TimeInterval?
    private var pending: Double?

    public init() {}

    /// The level to show now, or nil when it is held back as pending. A level that is not finite is ignored; a time
    /// that is not finite shows at once.
    public mutating func offer(_ level: Double, at time: TimeInterval) -> Double? {
        guard level.isFinite else { return nil }
        guard time.isFinite else {
            pending = nil
            return level
        }
        if let lastShown, time - lastShown < Self.interval - Self.slack {
            pending = level
            return nil
        }
        lastShown = time
        pending = nil
        return level
    }

    /// The pending level once `interval` has passed since the last one shown.
    public mutating func due(at time: TimeInterval) -> Double? {
        guard let level = pending, time.isFinite else { return nil }
        if let lastShown, time - lastShown < Self.interval - Self.slack { return nil }
        lastShown = time
        pending = nil
        return level
    }

    /// The pending level whatever the time, then forgets everything: the slide is over.
    public mutating func finish() -> Double? {
        let level = pending
        self = TrackpadOSDThrottle()
        return level
    }
}
