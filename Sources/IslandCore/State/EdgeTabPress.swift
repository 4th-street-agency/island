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
    /// How long the button may read up with no release arriving before the release counts as lost (review of
    /// feat/rail-drag, 2026-11-11). Long enough for a release already on its way to arrive first.
    public static let lostReleaseGrace: TimeInterval = 0.15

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
    /// The pointer less the tab's center at the press, so the tab stays under the finger where it was grabbed (review
    /// of feat/rail-drag, 2026-11-11). Zero when no center is given.
    public let grabOffset: CGSize
    public private(set) var phase: Phase = .pressing
    /// When the button was first read up with the press still on; nil while it reads down.
    private var upSince: TimeInterval?

    public init(at point: CGPoint, time: TimeInterval, tabCenter: CGPoint? = nil) {
        start = point
        startTime = time
        let center = tabCenter ?? point
        grabOffset = CGSize(width: point.x - center.x, height: point.y - center.y)
    }

    /// Where the tab's center goes for a pointer.
    public func tabCenter(for pointer: CGPoint) -> CGPoint {
        CGPoint(x: pointer.x - grabOffset.width, y: pointer.y - grabOffset.height)
    }

    /// The watchdog's reading of the button. True once it has read up for `lostReleaseGrace` with no release: the
    /// system swallowed the mouse up (a screen lock, Mission Control, a hot corner), and the press is over. Reading
    /// down again starts the grace over.
    public mutating func button(isDown: Bool, time: TimeInterval) -> Bool {
        guard !isDown else {
            upSince = nil
            return false
        }
        let since = upSince ?? time
        upSince = since
        return time - since >= Self.lostReleaseGrace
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

/// After a drop the rail does not open by itself under the pointer that just placed the tab: a dwell may be armed only
/// once the pointer has left the hot zone (review of feat/rail-drag, 2026-11-11). Hover to open is otherwise unchanged.
public struct EdgeDwellGate: Equatable, Sendable {
    public private(set) var held = false

    public init() {}

    public mutating func hold() {
        held = true
    }

    /// The pointer moved: true when a dwell may be armed. Leaving the hot zone lets go of a hold.
    public mutating func pointer(inHotZone: Bool) -> Bool {
        guard inHotZone else {
            held = false
            return false
        }
        return !held
    }
}
