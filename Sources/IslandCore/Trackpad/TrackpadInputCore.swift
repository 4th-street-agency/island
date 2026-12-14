import Foundation

/// Everything the force gate decides, as one value: the frame merger, the two recognizers (edge gestures and window
/// layout taps), the event hold machine and an ordered outbox of recognizer actions. The app wraps it in one lock fed by three threads (MultitouchSupport
/// frames, the click tap's pointer events, and main's tick, settings and reset), so every change happens in one order
/// and the actions come out in that order.
///
/// Both recognizers see every merged frame, the edge one first, and their actions are queued in that order. Only one is
/// ever armed: the layout recognizer may arm only while the edge one is not, and the edge one never arms with two or
/// more contacts. After every change to either the hold machine is told their combined phase (armed if either is
/// armed, else candidate if either is a candidate), so a click held for a candidate is dropped the moment the press
/// arms and replayed the moment it cannot. Each method that can release held events
/// returns that release; the caller has the tap perform it, in the order the releases were returned.
public struct TrackpadInputCore: Sendable {
    private var merger = TrackpadFrameMerger()
    private var recognizer: TrackpadGestureRecognizer
    private var layouts: TrackpadLayoutRecognizer
    private var hold = TrackpadEventHold()
    private var outbox: [TrackpadAction] = []
    /// The latest time any input carried, for the calls that bring none (settings, reset, a button down). Only used
    /// to check the hold deadline, where an earlier time can only replay later, never sooner.
    private var latestTime: TimeInterval = 0

    public init(options: TrackpadOptions) {
        recognizer = TrackpadGestureRecognizer(options: options)
        layouts = TrackpadLayoutRecognizer(options: options)
    }

    /// One pad's contacts: merged with the other pads', recognized by the edge recognizer and then the layout one (which
    /// may not arm while the edge one is armed), actions queued, then the hold phase synced.
    public mutating func frame(device: Int, contacts: [TrackpadContact], time: TimeInterval) -> TrackpadHoldRelease? {
        see(time)
        let merged = merger.merge(device: device, contacts: contacts, time: time)
        outbox += recognizer.handle(merged)
        outbox += layouts.handle(merged, mayArm: !recognizer.isArmed)
        return syncPhase(at: time)
    }

    /// The click tap's question about one pointer event.
    public mutating func pointer(_ kind: TrackpadPointerEvent, at time: TimeInterval)
        -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        see(time)
        return hold.event(kind, at: time)
    }

    /// The tap finished posting a replay through `number`.
    public mutating func replayed(through number: UInt64) {
        hold.replayed(through: number)
    }

    /// The tap's deadline timer fired.
    public mutating func expireHold(now: TimeInterval) -> TrackpadHoldRelease? {
        see(now)
        return hold.expire(now: now)
    }

    /// Replays everything held (the tap was disabled or is stopping).
    public mutating func flushHold() -> TrackpadHoldRelease? {
        hold.flush()
    }

    /// The watchdog: a silent candidate is dropped, a silent slide released, a silent armed press disarmed.
    public mutating func tick(now: TimeInterval) -> TrackpadHoldRelease? {
        see(now)
        outbox += recognizer.tick(now: now)
        outbox += layouts.tick(now: now)
        return syncPhase(at: now)
    }

    public mutating func update(options: TrackpadOptions) -> TrackpadHoldRelease? {
        outbox += recognizer.update(options: options)
        outbox += layouts.update(options: options)
        return syncPhase(at: latestTime)
    }

    /// Forgets every pad and both gestures (a layout's waiting first press too): releases a slide, disarms, and replays
    /// anything still held.
    public mutating func reset() -> TrackpadHoldRelease? {
        merger.reset()
        outbox += recognizer.reset()
        outbox += layouts.reset()
        let synced = syncPhase(at: latestTime)
        // Only a candidate holds events and leaving it replays them, so at most one of these two is non nil.
        let flushed = hold.flush()
        return synced ?? flushed
    }

    /// A physical button went down. Edge gestures only; does nothing while gated (the first level click is part of a
    /// deep press).
    @discardableResult
    public mutating func buttonDown() -> TrackpadHoldRelease? {
        outbox += recognizer.buttonDown()
        return syncPhase(at: latestTime)
    }

    /// The queued actions, oldest first, and an empty outbox.
    public mutating func takeActions() -> [TrackpadAction] {
        defer { outbox = [] }
        return outbox
    }

    /// When the tap must replay what it holds; nil when nothing is held.
    public var holdDeadline: TimeInterval? { hold.deadline }

    /// The pointer should stay detached: a press (edge or layout) is armed or a slide is engaged.
    public var holdsPointer: Bool { recognizer.isArmed || recognizer.isSliding || layouts.isArmed }

    /// Armed if either recognizer is armed, else candidate if either is a candidate, else idle.
    public var holdPhase: TrackpadHoldPhase {
        let phases = [recognizer.holdPhase, layouts.holdPhase]
        if phases.contains(.armed) { return .armed }
        if phases.contains(.candidate) { return .candidate }
        return .idle
    }

    // MARK: - Private

    private mutating func see(_ time: TimeInterval) {
        if time.isFinite, time > latestTime { latestTime = time }
    }

    private mutating func syncPhase(at time: TimeInterval) -> TrackpadHoldRelease? {
        hold.setPhase(Self.phase(holdPhase), at: time)
    }

    /// One to one.
    private static func phase(_ phase: TrackpadHoldPhase) -> TrackpadEventHold.Phase {
        switch phase {
        case .idle: return .idle
        case .candidate: return .candidate
        case .armed: return .armed
        }
    }
}
