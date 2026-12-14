import Foundation

/// Window layout taps: two force presses with the same 2, 3 or 4 fingers, the second landing within `doubleTapGap`
/// of the first's last lift, lay out that many windows. Frames in, actions out. Pure: no clock, no system calls.
///
/// A press is every frame from its first contact to the frame with none. Every contact must land within
/// `landWindow` of the first; the press arms no earlier than `landWindow` after the first landing, on the first frame
/// whose lowest contact pressure reaches `options.firmness.armThreshold` with 2 to 4 contacts whose layout is on.
/// Moving `TrackpadGestureRecognizer.slideTravel` from a landing point, a palm, five fingers, a late finger or
/// `mayArm` false (the edge recognizer is armed) blocks it until every finger lifts. Once armed it stays armed at any
/// pressure until the last lift, which returns `.disarm` (after `.layout` when it completes a double press). An
/// armed press counts when it lifts within `TrackpadGestureRecognizer.forceTapMaxHold` of arming, with no contact
/// moved `maxArmedMovement` from its arm point and no contact added. Ignores `options.forceGate`: layouts always need
/// the press.
public struct TrackpadLayoutRecognizer: Sendable {
    /// Every contact of a press lands within this of its first contact, and the press arms no earlier.
    public static let landWindow: TimeInterval = 0.10
    /// From the first press's last lift to the second press's first landing.
    public static let doubleTapGap: TimeInterval = 0.5
    /// An armed press counts only while every contact stays under this from where it was when the press armed.
    public static let maxArmedMovement = 0.03

    private struct Point: Sendable {
        var x: Double
        var y: Double

        init(_ c: TrackpadContact) {
            x = c.x
            y = c.y
        }

        func distance(to c: TrackpadContact) -> Double { hypot(c.x - x, c.y - y) }
    }

    /// The press under way, from its first landing to its last lift.
    private struct Press: Sendable {
        /// The first landing.
        var start: TimeInterval
        var landings: [Int32: Point] = [:]
        /// How many contacts the latest frame had.
        var contacts = 0
        /// Unarmed and never arming: waits for every finger to lift.
        var blocked = false
        var armedAt: TimeInterval?
        var armPoints: [Int32: Point] = [:]
        /// How many contacts there were when it armed.
        var armedCount = 0
        /// Armed but will not count: inert until every finger lifts.
        var spoiled = false
    }

    /// A press that counted, waiting for its second.
    private struct FirstPress: Sendable {
        var count: Int
        var lastLift: TimeInterval
    }

    private var options: TrackpadOptions
    private var press: Press?
    private var first: FirstPress?
    private var lastFrameTime: TimeInterval?
    /// Float slack for the thresholds, so 0.30 to 0.34 counts as 0.04.
    private static let slack = 1e-9

    public init(options: TrackpadOptions) {
        self.options = options
    }

    /// `armed` from `.arm` to `.disarm`; `candidate` while 2 or more contacts are down, no more than the largest enabled
    /// layout needs, and the press is not blocked; otherwise `idle`.
    public var holdPhase: TrackpadHoldPhase {
        guard let press else { return .idle }
        if press.armedAt != nil { return .armed }
        guard !press.blocked, press.contacts >= 2, let largest = options.largestLayoutFingers,
              press.contacts <= largest else { return .idle }
        return .candidate
    }

    public var isArmed: Bool { press?.armedAt != nil }

    /// `mayArm` false (the edge recognizer is armed) blocks the press, and spoils it if it is armed.
    public mutating func handle(_ frame: TrackpadFrame, mayArm: Bool) -> [TrackpadAction] {
        lastFrameTime = frame.time
        let contacts = frame.contacts

        if press == nil {
            guard !contacts.isEmpty else { return [] }
            if let first, frame.time - first.lastLift > Self.doubleTapGap + Self.slack { self.first = nil }
            press = Press(start: frame.time)
        }
        guard var p = press else { return [] }
        if contacts.isEmpty {
            press = nil
            return finish(p, at: frame.time)
        }

        p.contacts = contacts.count
        var spoils = !mayArm || contacts.count > 4 || contacts.contains { $0.size > TrackpadGestureRecognizer.palmSize }
        for c in contacts where p.landings[c.id] == nil {
            p.landings[c.id] = Point(c)
            if p.armedAt != nil || frame.time - p.start > Self.landWindow + Self.slack { spoils = true }
        }

        if p.armedAt != nil {
            let moved = contacts.contains { c in
                guard let from = p.armPoints[c.id] else { return true }
                return from.distance(to: c) >= Self.maxArmedMovement - Self.slack
            }
            if spoils || moved { p.spoiled = true }
            press = p
            return []
        }

        let travelled = contacts.contains { c in
            guard let from = p.landings[c.id] else { return true }
            return from.distance(to: c) >= TrackpadGestureRecognizer.slideTravel - Self.slack
        }
        if spoils || travelled { p.blocked = true }
        guard !p.blocked, canArm(contacts, start: p.start, time: frame.time) else {
            press = p
            return []
        }
        p.armedAt = frame.time
        p.armedCount = contacts.count
        p.armPoints = Dictionary(uniqueKeysWithValues: contacts.map { ($0.id, Point($0)) })
        press = p
        return [.arm]
    }

    /// The watchdog: a candidate whose frames stop for `TrackpadGestureRecognizer.candidateWatchdog` is dropped, and an
    /// armed press is disarmed after `TrackpadGestureRecognizer.slideWatchdog`. Either way the next press is a first.
    public mutating func tick(now: TimeInterval) -> [TrackpadAction] {
        guard let p = press, let last = lastFrameTime else { return [] }
        let silent = now - last
        if p.armedAt != nil {
            guard silent > TrackpadGestureRecognizer.slideWatchdog else { return [] }
            press = nil
            first = nil
            return [.disarm]
        }
        guard !p.blocked, silent > TrackpadGestureRecognizer.candidateWatchdog else { return [] }
        press = nil
        first = nil
        return []
    }

    /// Stores the options. An armed press whose layout is now off stays armed and inert until it lifts.
    public mutating func update(options new: TrackpadOptions) -> [TrackpadAction] {
        options = new
        if var p = press, p.armedAt != nil, !enabled(p.armedCount) {
            p.spoiled = true
            press = p
        }
        return []
    }

    /// Disarms an armed press and forgets everything, a waiting first press included.
    public mutating func reset() -> [TrackpadAction] {
        let out: [TrackpadAction] = isArmed ? [.disarm] : []
        press = nil
        first = nil
        return out
    }

    /// Every contact landed in time and the press is not blocked: arms once the land window has closed, the count's
    /// layout is on and the lightest contact is at the threshold.
    private func canArm(_ contacts: [TrackpadContact], start: TimeInterval, time: TimeInterval) -> Bool {
        guard time - start >= Self.landWindow - Self.slack, enabled(contacts.count),
              let lightest = contacts.map(\.pressure).min() else { return false }
        return lightest >= options.firmness.armThreshold
    }

    /// The last finger lifted. A press that counts either completes a waiting first press with the same count or
    /// becomes the first press itself; any other press forgets the first press.
    private mutating func finish(_ p: Press, at time: TimeInterval) -> [TrackpadAction] {
        guard let armedAt = p.armedAt else {
            first = nil
            return []
        }
        guard !p.spoiled, time - armedAt <= TrackpadGestureRecognizer.forceTapMaxHold + Self.slack,
              let layout = TrackpadWindowLayout(fingers: p.armedCount), options.layoutEnabled(layout) else {
            first = nil
            return [.disarm]
        }
        if let first, first.count == p.armedCount {
            self.first = nil
            return [.layout(layout), .disarm]
        }
        first = FirstPress(count: p.armedCount, lastLift: time)
        return [.disarm]
    }

    private func enabled(_ count: Int) -> Bool {
        TrackpadWindowLayout(fingers: count).map(options.layoutEnabled) ?? false
    }
}
