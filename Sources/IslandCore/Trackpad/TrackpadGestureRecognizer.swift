import Foundation

/// One finger on the pad. `size` is the raw major axis from the bridge; only touching contacts are passed.
public struct TrackpadContact: Equatable, Sendable {
    public var id: Int32
    public var x: Double
    public var y: Double
    public var size: Double
    /// Raw MultitouchSupport pressure, 0 or more (see `TrackpadPressure`).
    public var pressure: Double

    public init(id: Int32, x: Double, y: Double, size: Double, pressure: Double = 0) {
        self.id = id
        self.x = x
        self.y = y
        self.size = size
        self.pressure = pressure
    }
}

/// Every contact at one moment, with the time in seconds.
public struct TrackpadFrame: Equatable, Sendable {
    public var contacts: [TrackpadContact]
    public var time: TimeInterval

    public init(contacts: [TrackpadContact], time: TimeInterval) {
        self.contacts = contacts
        self.time = time
    }
}

public enum TrackpadAction: Equatable, Sendable {
    case engage(TrackpadEdge)
    /// `travel` is the finger's `y` minus the `y` where the slide engaged.
    case slide(TrackpadEdge, travel: Double)
    case release
    case tap(TrackpadCorner)
    /// The force gate armed: a deep press in a zone. The pointer holds still and clicks are swallowed until `.disarm`.
    case arm
    /// The armed press ended (lift, watchdog, reset). Always follows an `.arm`, and any `.release` it comes with.
    case disarm
    /// A double force press with this many fingers finished: lay out the windows. Always followed by `.disarm`.
    case layout(TrackpadWindowLayout)
}

/// Where the force gate is for the current press, for holding back clicks: `candidate` while a finger that landed in
/// an enabled zone has not armed yet (held clicks wait), `armed` from the arm until the disarm (clicks and pointer
/// motion are swallowed). Always `idle` when the gate is off.
public enum TrackpadHoldPhase: Sendable, Equatable {
    case idle, candidate, armed
}

/// Frames in, actions out. Pure: no clock, no system calls. Every call that ends an engaged slide returns
/// `.release`, and a cancelled candidate returns nothing.
///
/// With `TrackpadOptions.forceGate` on, a candidate does nothing until its pressure reaches
/// `options.firmness.armThreshold`, which returns `.arm`. Moving `slideTravel` from the landing point before that makes
/// it pointer motion until every finger lifts. Once armed the press stays armed at any lighter pressure until it lifts
/// (or reads under `TrackpadPressure.releaseFloor`), and every way it ends returns `.disarm`, after `.release` when it
/// was sliding. An armed slide measures its travel from the arm point; an armed corner taps on lift, under
/// `tapMaxMovement` from the arm point and within `forceTapMaxHold` of arming.
public struct TrackpadGestureRecognizer: Sendable {
    public static let slideTravel = 0.04
    public static let horizontalRatio = 0.5
    public static let tapMaxDuration: TimeInterval = 0.25
    public static let tapMaxMovement = 0.02
    /// Gated corner taps: the longest an armed corner press may last, from arming to lift, and still tap.
    public static let forceTapMaxHold: TimeInterval = 1.0
    public static let palmSize = 16.0
    /// A candidate whose frames stop for this long is dropped.
    public static let candidateWatchdog: TimeInterval = 0.3
    /// An engaged slide whose frames stop for this long is released. Longer than the candidate's, since a finger held
    /// still mid slide may send no frames; still bounds a lost lift frame. 1.5 s is a default: tune on hardware.
    /// An armed press (any state) is disarmed after the same silence.
    public static let slideWatchdog: TimeInterval = 1.5

    /// The corner tap a slide candidate may still turn out to be, when it landed in an enabled corner square too.
    private struct CornerTap: Sendable {
        var corner: TrackpadCorner
        var landTime: TimeInterval
        /// The farthest the finger has been from the landing point (once armed, the arm point) so far.
        var maxMove: Double
    }

    private enum State: Sendable {
        case idle
        /// `maxDx` is the widest horizontal excursion from the landing point so far. `tap` is set when the landing
        /// was in an enabled corner square as well as the edge band: lifting as a tap taps, moving along the edge
        /// slides. `armedAt` is when the force gate armed; arming moves the landing point to where it armed and
        /// clears `maxDx` and the tap's `maxMove`, so everything after is measured from the arm point.
        case slideCandidate(id: Int32, edge: TrackpadEdge, landX: Double, landY: Double, maxDx: Double, tap: CornerTap?,
                            armedAt: TimeInterval?)
        case sliding(id: Int32, edge: TrackpadEdge, engageY: Double, armed: Bool)
        /// Arming moves the landing point and clears `maxMove` as for a slide candidate.
        case tapCandidate(id: Int32, corner: TrackpadCorner, landX: Double, landY: Double, landTime: TimeInterval,
                          maxMove: Double, armedAt: TimeInterval?)
        /// Waits for a frame with no contacts before anything can start again; `armed` disarms on that frame.
        case blocked(armed: Bool)
    }

    private var options: TrackpadOptions
    private var state: State = .idle
    private var lastFrameTime: TimeInterval?
    /// Float slack for the travel thresholds, so 0.40 to 0.44 counts as 0.04.
    private static let slack = 1e-9

    public init(options: TrackpadOptions) {
        self.options = options
    }

    public var isSliding: Bool {
        if case .sliding = state { return true }
        return false
    }

    public var holdPhase: TrackpadHoldPhase {
        switch state {
        case .idle:
            return .idle
        case .blocked(let armed), .sliding(_, _, _, let armed):
            return armed ? .armed : .idle
        case .slideCandidate(_, _, _, _, _, _, let armedAt), .tapCandidate(_, _, _, _, _, _, let armedAt):
            if armedAt != nil { return .armed }
            return options.forceGate ? .candidate : .idle
        }
    }

    public var isArmed: Bool { holdPhase == .armed }

    public mutating func handle(_ frame: TrackpadFrame) -> [TrackpadAction] {
        lastFrameTime = frame.time
        let contacts = frame.contacts
        let cancelling = contacts.count >= 2 || contacts.contains { $0.size > Self.palmSize }

        if case .idle = state {
            guard let only = contacts.first else { return [] }
            if cancelling { state = .blocked(armed: false); return [] }
            let landing = TrackpadEdgeZones.landing(x: only.x, y: only.y, options: options)
            if let edge = landing.edge {
                let tap = landing.corner.map { CornerTap(corner: $0, landTime: frame.time, maxMove: 0) }
                state = .slideCandidate(id: only.id, edge: edge, landX: only.x, landY: only.y, maxDx: 0, tap: tap,
                                        armedAt: nil)
            } else if let corner = landing.corner {
                state = .tapCandidate(id: only.id, corner: corner, landX: only.x, landY: only.y,
                                      landTime: frame.time, maxMove: 0, armedAt: nil)
            } else {
                state = .blocked(armed: false)
                return []
            }
            // A press already deep on its first frame arms at once.
            return armIfPressed(only, time: frame.time)
        }

        if cancelling {
            // A second finger or a palm ends any slide, but an armed press stays armed until every finger lifts.
            let released = isSliding
            state = .blocked(armed: isArmed)
            return released ? [.release] : []
        }

        switch state {
        case .idle:
            return []
        case .blocked(let armed):
            guard contacts.isEmpty else { return [] }
            state = .idle
            return armed ? [.disarm] : []
        case .slideCandidate(let id, let edge, let landX, let landY, let previousMaxDx, let previousTap, let armedAt):
            guard let c = contacts.first(where: { $0.id == id }) else {
                let lifted = contacts.isEmpty
                if let armedAt {
                    let corner = previousTap.map { ($0.corner, $0.maxMove) }
                    return leaveArmed(lifted ? .lifted : .othersDown, corner: corner, armedAt: armedAt,
                                      time: frame.time)
                }
                state = lifted ? .idle : .blocked(armed: false)
                if lifted, !options.forceGate, let tap = previousTap,
                   Self.isTap(landTime: tap.landTime, maxMove: tap.maxMove, liftTime: frame.time) {
                    return [.tap(tap.corner)]
                }
                return []
            }
            if options.forceGate, armedAt == nil {
                return unarmed(c, landX: landX, landY: landY, time: frame.time)
            }
            if let armedAt, c.pressure < TrackpadPressure.releaseFloor {
                return leaveArmed(.underFloor, corner: previousTap.map { ($0.corner, $0.maxMove) },
                                  armedAt: armedAt, time: frame.time)
            }
            let armed = armedAt != nil
            var tap = previousTap
            tap?.maxMove = max(previousTap?.maxMove ?? 0, hypot(c.x - landX, c.y - landY))
            // The widest sideways excursion, not the current one: going out and curving back is still sideways.
            let maxDx = max(previousMaxDx, abs(c.x - landX)), dy = abs(c.y - landY)
            if dy >= Self.slideTravel - Self.slack {
                // Decided once, the first time the vertical travel is reached: mostly vertical engages, else the
                // finger is pointer motion (or, armed, inert) until it lifts.
                if maxDx < Self.horizontalRatio * dy {
                    state = .sliding(id: id, edge: edge, engageY: c.y, armed: armed)
                    return [.engage(edge)]
                }
                state = .blocked(armed: armed)
                return []
            }
            if maxDx >= Self.slideTravel - Self.slack {
                state = .blocked(armed: armed)
                return []
            }
            state = .slideCandidate(id: id, edge: edge, landX: landX, landY: landY, maxDx: maxDx, tap: tap,
                                    armedAt: armedAt)
            return []
        case .sliding(let id, let edge, let engageY, let armed):
            guard let c = contacts.first(where: { $0.id == id }) else {
                let lifted = contacts.isEmpty
                // Another finger still down keeps an armed press armed until it lifts too.
                state = lifted ? .idle : .blocked(armed: armed)
                return armed && lifted ? [.release, .disarm] : [.release]
            }
            if armed, c.pressure < TrackpadPressure.releaseFloor {
                state = .blocked(armed: false)
                return [.release, .disarm]
            }
            return [.slide(edge, travel: c.y - engageY)]
        case .tapCandidate(let id, let corner, let landX, let landY, let landTime, let maxMove, let armedAt):
            guard let c = contacts.first(where: { $0.id == id }) else {
                let lifted = contacts.isEmpty
                if let armedAt {
                    return leaveArmed(lifted ? .lifted : .othersDown, corner: (corner, maxMove), armedAt: armedAt,
                                      time: frame.time)
                }
                state = lifted ? .idle : .blocked(armed: false)
                if lifted, !options.forceGate, Self.isTap(landTime: landTime, maxMove: maxMove, liftTime: frame.time) {
                    return [.tap(corner)]
                }
                return []
            }
            if options.forceGate, armedAt == nil {
                return unarmed(c, landX: landX, landY: landY, time: frame.time)
            }
            if let armedAt, c.pressure < TrackpadPressure.releaseFloor {
                return leaveArmed(.underFloor, corner: (corner, maxMove), armedAt: armedAt, time: frame.time)
            }
            let moved = max(maxMove, hypot(c.x - landX, c.y - landY))
            state = .tapCandidate(id: id, corner: corner, landX: landX, landY: landY, landTime: landTime,
                                  maxMove: moved, armedAt: armedAt)
            return []
        }
    }

    /// A button press cancels any candidate and releases a slide; the finger stays blocked until it lifts. While the
    /// force gate is on it does nothing: the first level click is part of a deep press.
    public mutating func buttonDown() -> [TrackpadAction] {
        guard !options.forceGate else { return [] }
        switch state {
        case .idle, .blocked:
            return []
        case .slideCandidate, .tapCandidate:
            state = .blocked(armed: isArmed)
            return []
        case .sliding:
            state = .blocked(armed: isArmed)
            return [.release]
        }
    }

    /// The watchdog: frames that stop arriving mid-gesture drop a candidate after `candidateWatchdog` and release a
    /// slide after `slideWatchdog`. An armed press, in any state, is disarmed after `slideWatchdog`.
    public mutating func tick(now: TimeInterval) -> [TrackpadAction] {
        guard let last = lastFrameTime else { return [] }
        let silent = now - last
        switch state {
        case .idle:
            return []
        case .blocked(let armed):
            guard armed, silent > Self.slideWatchdog else { return [] }
            state = .idle
            return [.disarm]
        case .slideCandidate(_, _, _, _, _, _, let armedAt), .tapCandidate(_, _, _, _, _, _, let armedAt):
            if armedAt != nil {
                guard silent > Self.slideWatchdog else { return [] }
                state = .idle
                return [.disarm]
            }
            guard silent > Self.candidateWatchdog else { return [] }
            state = .idle
            return []
        case .sliding(_, _, _, let armed):
            guard silent > Self.slideWatchdog else { return [] }
            state = .idle
            return armed ? [.release, .disarm] : [.release]
        }
    }

    /// Stores the options. A slide or candidate whose zone is now off is released or cancelled; an armed press stays
    /// armed (and inert) until it lifts.
    public mutating func update(options new: TrackpadOptions) -> [TrackpadAction] {
        options = new
        switch state {
        case .slideCandidate(let id, let edge, let landX, let landY, let maxDx, let tap, let armedAt):
            // A landing in both an edge band and a corner square keeps whichever part is still on.
            let keptTap = tap.flatMap { enabled($0.corner) ? $0 : nil }
            if enabled(edge) {
                state = .slideCandidate(id: id, edge: edge, landX: landX, landY: landY, maxDx: maxDx, tap: keptTap,
                                        armedAt: armedAt)
            } else if let keptTap {
                state = .tapCandidate(id: id, corner: keptTap.corner, landX: landX, landY: landY,
                                      landTime: keptTap.landTime, maxMove: keptTap.maxMove, armedAt: armedAt)
            } else {
                state = .blocked(armed: armedAt != nil)
            }
            return []
        case .tapCandidate(_, let corner, _, _, _, _, let armedAt):
            if !enabled(corner) { state = .blocked(armed: armedAt != nil) }
            return []
        case .sliding(_, let edge, _, let armed):
            if !enabled(edge) {
                state = .blocked(armed: armed)
                return [.release]
            }
            return []
        case .idle, .blocked:
            return []
        }
    }

    /// Releases a slide, disarms an armed press and forgets everything.
    public mutating func reset() -> [TrackpadAction] {
        var out: [TrackpadAction] = isSliding ? [.release] : []
        if isArmed { out.append(.disarm) }
        state = .idle
        return out
    }

    /// A gated candidate that has not armed: moving `slideTravel` from the landing point makes it pointer motion until
    /// every finger lifts; reaching the arm threshold arms it.
    private mutating func unarmed(_ c: TrackpadContact, landX: Double, landY: Double, time: TimeInterval)
        -> [TrackpadAction] {
        if hypot(c.x - landX, c.y - landY) >= Self.slideTravel - Self.slack {
            state = .blocked(armed: false)
            return []
        }
        return armIfPressed(c, time: time)
    }

    /// Arms a gated, unarmed candidate whose pressure reached the threshold, measuring from where it armed from now on.
    private mutating func armIfPressed(_ c: TrackpadContact, time: TimeInterval) -> [TrackpadAction] {
        guard options.forceGate, c.pressure >= options.firmness.armThreshold else { return [] }
        switch state {
        case .slideCandidate(let id, let edge, _, _, _, let tap, nil):
            let restarted = tap.map { CornerTap(corner: $0.corner, landTime: $0.landTime, maxMove: 0) }
            state = .slideCandidate(id: id, edge: edge, landX: c.x, landY: c.y, maxDx: 0, tap: restarted, armedAt: time)
            return [.arm]
        case .tapCandidate(let id, let corner, _, _, let landTime, _, nil):
            state = .tapCandidate(id: id, corner: corner, landX: c.x, landY: c.y, landTime: landTime, maxMove: 0,
                                  armedAt: time)
            return [.arm]
        default:
            return []
        }
    }

    /// How the armed contact of a candidate left.
    private enum Leaving {
        /// Every finger is up.
        case lifted
        /// It is gone but another finger is still down.
        case othersDown
        /// Still listed, but its pressure fell under the release floor: a lift in progress.
        case underFloor
    }

    /// The armed contact of a candidate left. Lifted or under the floor, a corner taps if it qualifies, then the press
    /// disarms (under the floor the finger is still down, so nothing starts again until it lifts). With another finger
    /// still down the press stays armed and inert until that one lifts too.
    private mutating func leaveArmed(_ leaving: Leaving, corner: (TrackpadCorner, Double)?, armedAt: TimeInterval,
                                     time: TimeInterval) -> [TrackpadAction] {
        switch leaving {
        case .othersDown:
            state = .blocked(armed: true)
            return []
        case .lifted:
            state = .idle
        case .underFloor:
            state = .blocked(armed: false)
        }
        var out: [TrackpadAction] = []
        if let (corner, maxMove) = corner, time - armedAt <= Self.forceTapMaxHold, maxMove < Self.tapMaxMovement {
            out.append(.tap(corner))
        }
        out.append(.disarm)
        return out
    }

    /// A lift `liftTime` after landing, never having moved `tapMaxMovement` from the landing point, is a tap.
    private static func isTap(landTime: TimeInterval, maxMove: Double, liftTime: TimeInterval) -> Bool {
        liftTime - landTime <= tapMaxDuration && maxMove < tapMaxMovement
    }

    private func enabled(_ edge: TrackpadEdge) -> Bool {
        edge == .right ? options.volume : options.brightness
    }

    private func enabled(_ corner: TrackpadCorner) -> Bool {
        corner == .topLeft ? options.tapPlayPause : options.tapMute
    }
}
