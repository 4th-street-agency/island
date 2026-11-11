import CoreGraphics
import Foundation

/// One press on the rail's resting tab, from mouse down to mouse up (rail drag, Isaac 2026-11-11). Pressed and
/// released within 0.25 s and under 4 pt of movement is a click (the rail opens, as a dwell opens it). Held for
/// 0.25 s it lifts, and the tab then follows the pointer until it is let go (a drop) or Escape puts it back. Moving
/// 4 pt or more before 0.25 s is neither: no click and no lift, so a pass over the tab on the way somewhere else does
/// nothing. Pure: the rail controller feeds it the pointer and the clock.
public struct EdgeTabPress: Equatable, Sendable {
    public static let liftDelay: TimeInterval = 0.25
    public static let clickSlop: CGFloat = 4
    /// The lifted tab's scale (Isaac 2026-11-11).
    public static let liftScale: CGFloat = 1.15

    public enum Phase: Equatable, Sendable {
        case pressing, lifted
        /// Moved before the lift, or put back with Escape: the press does nothing more.
        case ignored
    }

    public enum Outcome: Equatable, Sendable {
        case click, drop, none
    }

    public let start: CGPoint
    public let startTime: TimeInterval
    public private(set) var phase: Phase = .pressing

    public init(at point: CGPoint, time: TimeInterval) {
        start = point
        startTime = time
    }

    /// The clock ticked with the button still down: a press held for the lift delay lifts.
    public mutating func held(time: TimeInterval) {
        if phase == .pressing, time - startTime >= Self.liftDelay { phase = .lifted }
    }

    /// The pointer moved with the button down. The hold is checked first, so a move after 0.25 s is a drag even when
    /// the timer has not ticked yet.
    public mutating func moved(to point: CGPoint, time: TimeInterval) {
        held(time: time)
        if phase == .pressing, distance(to: point) >= Self.clickSlop { phase = .ignored }
    }

    /// Escape during the press or the drag.
    public mutating func cancel() {
        phase = .ignored
    }

    /// The button came up.
    public mutating func released(at point: CGPoint, time: TimeInterval) -> Outcome {
        moved(to: point, time: time)
        switch phase {
        case .pressing: return .click
        case .lifted: return .drop
        case .ignored: return .none
        }
    }

    private func distance(to point: CGPoint) -> CGFloat {
        hypot(point.x - start.x, point.y - start.y)
    }
}
