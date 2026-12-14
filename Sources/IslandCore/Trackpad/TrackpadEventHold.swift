import Foundation

/// The pointer events the click tap asks about. `dragged` is the left button's drag.
public enum TrackpadPointerEvent: Sendable, Equatable {
    case leftDown, leftUp, moved, dragged, pressure
    case rightDown, rightUp, rightDragged
}

/// What the tap does with one event. `hold` carries the sequence number the tap files its copy under.
public enum TrackpadEventVerdict: Sendable, Equatable {
    case pass, swallow, hold(UInt64)
}

/// What the tap does with its held copies, every one numbered up to and including `through`.
public enum TrackpadHoldRelease: Sendable, Equatable {
    case replay(through: UInt64)
    case drop(through: UInt64)
}

/// Decides, per pointer event, whether a force gated press lets it through, swallows it or holds it
/// back, and when held events are replayed in order or dropped. Pure: times come in from the caller,
/// and only kinds and numbers are kept (the tap keeps the event copies).
///
/// Invariants, for the left and right buttons alike: a delivered down always has its up delivered,
/// a swallowed down always has its up swallowed, nothing is held past `maxHold`, and replays keep
/// their order. Each button pairs its own down and up.
public struct TrackpadEventHold: Sendable {
    /// The gesture state this machine follows. The input core maps the recognizer's phase onto it.
    public enum Phase: Sendable, Equatable {
        case idle, candidate, armed
    }

    /// The longest any event is held, measured from the first held event.
    public static let maxHold: TimeInterval = 0.25

    /// What became of a button's last down.
    private enum Fate: Sendable, Equatable {
        case none, held, delivered, swallowed
    }

    private enum Button: Sendable {
        case left, right
    }

    private var phase: Phase = .idle
    private var leftFate: Fate = .none
    private var rightFate: Fate = .none
    /// Numbers start at 1 and only grow; only held events take one.
    private var lastNumber: UInt64 = 0
    /// When the first event still waiting on a decision was held; nil when none waits. The waiting
    /// events always run through `lastNumber`, since only a candidate's press adds to them.
    private var heldSince: TimeInterval?
    /// This candidate already ran past the deadline once, so the rest of its press passes.
    private var expired = false
    /// The highest replay handed to the tap and not yet acknowledged.
    private var pendingReplay: UInt64?

    public init() {}

    /// When the held events must be replayed: the first held event's time plus `maxHold`.
    public var deadline: TimeInterval? {
        heldSince.map { $0 + Self.maxHold }
    }

    public mutating func event(_ kind: TrackpadPointerEvent, at time: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        // A deadline the tap's timer has not reached yet still counts, so order stays intact.
        let late = expire(now: time)
        let (verdict, release) = decide(kind, at: time)
        return (verdict, Self.merge(late, release))
    }

    public mutating func setPhase(_ next: Phase, at time: TimeInterval) -> TrackpadHoldRelease? {
        let late = expire(now: time)
        guard next != phase else { return late }
        let leaving = phase
        phase = next
        guard leaving == .candidate else { return late }
        expired = false
        guard heldSince != nil else { return late }
        if next == .armed {
            // Arming drops every held event, so a held down's up is swallowed too.
            if leftFate == .held { leftFate = .swallowed }
            if rightFate == .held { rightFate = .swallowed }
            heldSince = nil
            return .drop(through: lastNumber)
        }
        return replayHeld()
    }

    /// Replays the held events once the deadline has passed. The rest of the press then passes.
    public mutating func expire(now: TimeInterval) -> TrackpadHoldRelease? {
        guard let deadline, now >= deadline else { return nil }
        if phase == .candidate { expired = true }
        return replayHeld()
    }

    /// Replays everything held.
    public mutating func flush() -> TrackpadHoldRelease? {
        guard heldSince != nil else { return nil }
        return replayHeld()
    }

    /// The tap finished posting a replay through `number`.
    public mutating func replayed(through number: UInt64) {
        if let pending = pendingReplay, number >= pending { pendingReplay = nil }
    }

    // MARK: - Rules

    private mutating func decide(_ kind: TrackpadPointerEvent, at time: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        switch kind {
        case .leftDown:
            return down(.left, at: time)
        case .rightDown:
            return down(.right, at: time)
        case .leftUp:
            return up(.left, at: time)
        case .rightUp:
            return up(.right, at: time)
        case .dragged:
            return dragged(.left, at: time)
        case .rightDragged:
            return dragged(.right, at: time)
        case .moved:
            return (phase == .armed ? .swallow : .pass, nil)
        case .pressure:
            if phase == .armed { return (.swallow, nil) }
            if leftFate == .held || rightFate == .held { return (hold(at: time), nil) }
            return (.pass, nil)
        }
    }

    private mutating func down(_ button: Button, at time: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        switch phase {
        case .idle:
            self[fate: button] = .delivered
            return passBehindReplay()
        case .candidate where expired:
            self[fate: button] = .delivered
            return passBehindReplay()
        case .candidate:
            self[fate: button] = .held
            return (hold(at: time), nil)
        case .armed:
            self[fate: button] = .swallowed
            return (.swallow, nil)
        }
    }

    private mutating func up(_ button: Button, at time: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        let was = self[fate: button]
        self[fate: button] = .none
        switch was {
        case .held:
            // Only a candidate holds a down, so the click ended before it armed: replay now.
            let verdict = hold(at: time)
            return (verdict, replayHeld())
        case .swallowed:
            return (.swallow, nil)
        case .delivered, .none:
            return passBehindReplay()
        }
    }

    private mutating func dragged(_ button: Button, at time: TimeInterval) -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        let fate = self[fate: button]
        if fate == .held { return (hold(at: time), nil) }
        if fate == .swallowed || phase == .armed { return (.swallow, nil) }
        return passBehindReplay()
    }

    private subscript(fate button: Button) -> Fate {
        get {
            switch button {
            case .left: leftFate
            case .right: rightFate
            }
        }
        set {
            switch button {
            case .left: leftFate = newValue
            case .right: rightFate = newValue
            }
        }
    }

    private mutating func hold(at time: TimeInterval) -> TrackpadEventVerdict {
        lastNumber += 1
        if heldSince == nil { heldSince = time }
        return .hold(lastNumber)
    }

    /// A button event that would pass waits at the end of a replay the tap is still posting.
    private mutating func passBehindReplay() -> (TrackpadEventVerdict, TrackpadHoldRelease?) {
        guard pendingReplay != nil else { return (.pass, nil) }
        lastNumber += 1
        pendingReplay = lastNumber
        return (.hold(lastNumber), .replay(through: lastNumber))
    }

    private mutating func replayHeld() -> TrackpadHoldRelease {
        // A replay delivers every held event, so a held down's up is delivered too.
        if leftFate == .held { leftFate = .delivered }
        if rightFate == .held { rightFate = .delivered }
        heldSince = nil
        pendingReplay = lastNumber
        return .replay(through: lastNumber)
    }

    /// Two replays in one answer collapse into the later one; the tap posts in number order.
    private static func merge(_ first: TrackpadHoldRelease?, _ second: TrackpadHoldRelease?) -> TrackpadHoldRelease? {
        switch (first, second) {
        case (nil, let only), (let only, nil):
            return only
        case (.replay(let a)?, .replay(let b)?):
            return .replay(through: max(a, b))
        case (_, let later):
            // A late deadline only ever replays, and an event only ever adds a replay.
            return later
        }
    }
}
