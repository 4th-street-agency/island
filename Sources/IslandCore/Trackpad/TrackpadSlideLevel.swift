import Foundation

/// The level of one engaged slide: it eases from the system level at engage to the level under the finger over
/// `easeDuration`, then follows the finger directly. Pure: the caller passes the clock.
public struct TrackpadSlideLevel: Equatable, Sendable {
    public static let easeDuration: TimeInterval = 0.15

    /// The system level read at engage, clamped to 0...1.
    public let start: Double
    /// The finger's mapped level at the latest accepted `follow`; nil before the first one.
    public private(set) var target: Double?
    private var easeStart: TimeInterval?

    public init(start: Double) {
        self.start = start.isFinite ? min(max(start, 0), 1) : 0
    }

    /// Moves the target to the level under a finger at `y`. A `y` or `time` that is not finite is ignored. The first
    /// accepted call starts the ease clock.
    public mutating func follow(y: Double, at time: TimeInterval) {
        guard time.isFinite, let level = TrackpadLevel.mapped(y: y) else { return }
        if easeStart == nil { easeStart = time }
        target = level
    }

    /// The level to apply at `time`, nil before the first `follow`. A time that is not finite gives the target.
    public func level(at time: TimeInterval) -> Double? {
        guard let target, let easeStart else { return nil }
        guard time.isFinite else { return target }
        let elapsed = time - easeStart
        if elapsed >= Self.easeDuration { return target }
        let p = min(max(elapsed / Self.easeDuration, 0), 1)
        let eased = p * p * (3 - 2 * p)
        return start + (target - start) * eased
    }

    /// True once the ease is over, so the level is the finger's own.
    public func isSettled(at time: TimeInterval) -> Bool {
        guard let easeStart else { return false }
        return !time.isFinite || time - easeStart >= Self.easeDuration
    }
}
