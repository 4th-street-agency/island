import Foundation

/// One finger on the pad. `size` is the raw major axis from the bridge; only touching contacts are passed.
public struct TrackpadContact: Equatable, Sendable {
    public var id: Int32
    public var x: Double
    public var y: Double
    public var size: Double

    public init(id: Int32, x: Double, y: Double, size: Double) {
        self.id = id
        self.x = x
        self.y = y
        self.size = size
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
}

/// Frames in, actions out. Pure: no clock, no system calls. Every call that ends an engaged slide returns
/// `.release`, and a cancelled candidate returns nothing.
public struct TrackpadGestureRecognizer: Sendable {
    public static let slideTravel = 0.04
    public static let horizontalRatio = 0.5
    public static let tapMaxDuration: TimeInterval = 0.25
    public static let tapMaxMovement = 0.02
    public static let palmSize = 16.0
    public static let watchdog: TimeInterval = 0.3

    private enum State: Sendable {
        case idle
        case slideCandidate(id: Int32, edge: TrackpadEdge, landX: Double, landY: Double)
        case sliding(id: Int32, edge: TrackpadEdge, engageY: Double)
        case tapCandidate(id: Int32, corner: TrackpadCorner, landX: Double, landY: Double, landTime: TimeInterval, maxMove: Double)
        /// Waits for a frame with no contacts before anything can start again.
        case blocked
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

    public mutating func handle(_ frame: TrackpadFrame) -> [TrackpadAction] {
        lastFrameTime = frame.time
        let contacts = frame.contacts
        let cancelling = contacts.count >= 2 || contacts.contains { $0.size > Self.palmSize }

        if case .idle = state {
            guard let only = contacts.first else { return [] }
            if cancelling { state = .blocked; return [] }
            switch TrackpadEdgeZones.zone(x: only.x, y: only.y, options: options) {
            case .edge(let edge):
                state = .slideCandidate(id: only.id, edge: edge, landX: only.x, landY: only.y)
            case .corner(let corner):
                state = .tapCandidate(id: only.id, corner: corner, landX: only.x, landY: only.y,
                                      landTime: frame.time, maxMove: 0)
            case nil:
                state = .blocked
            }
            return []
        }

        if cancelling {
            let released = isSliding
            state = .blocked
            return released ? [.release] : []
        }

        switch state {
        case .idle:
            return []
        case .blocked:
            if contacts.isEmpty { state = .idle }
            return []
        case .slideCandidate(let id, let edge, let landX, let landY):
            guard let c = contacts.first(where: { $0.id == id }) else {
                state = contacts.isEmpty ? .idle : .blocked
                return []
            }
            let dx = abs(c.x - landX), dy = abs(c.y - landY)
            if dy >= Self.slideTravel - Self.slack, dx < Self.horizontalRatio * dy {
                state = .sliding(id: id, edge: edge, engageY: c.y)
                return [.engage(edge)]
            }
            if dx >= Self.slideTravel - Self.slack { state = .blocked }
            return []
        case .sliding(let id, let edge, let engageY):
            guard let c = contacts.first(where: { $0.id == id }) else {
                state = contacts.isEmpty ? .idle : .blocked
                return [.release]
            }
            return [.slide(edge, travel: c.y - engageY)]
        case .tapCandidate(let id, let corner, let landX, let landY, let landTime, let maxMove):
            guard let c = contacts.first(where: { $0.id == id }) else {
                let lifted = contacts.isEmpty
                state = lifted ? .idle : .blocked
                if lifted, frame.time - landTime <= Self.tapMaxDuration, maxMove < Self.tapMaxMovement {
                    return [.tap(corner)]
                }
                return []
            }
            let moved = max(maxMove, hypot(c.x - landX, c.y - landY))
            state = .tapCandidate(id: id, corner: corner, landX: landX, landY: landY, landTime: landTime, maxMove: moved)
            return []
        }
    }

    /// A button press cancels any candidate and releases a slide. The finger stays blocked until it lifts.
    public mutating func buttonDown() -> [TrackpadAction] {
        switch state {
        case .idle, .blocked:
            return []
        case .slideCandidate, .tapCandidate:
            state = .blocked
            return []
        case .sliding:
            state = .blocked
            return [.release]
        }
    }

    /// The watchdog: frames that stop arriving mid-gesture release a slide and drop a candidate.
    public mutating func tick(now: TimeInterval) -> [TrackpadAction] {
        guard let last = lastFrameTime, now - last > Self.watchdog else { return [] }
        switch state {
        case .idle, .blocked:
            return []
        case .slideCandidate, .tapCandidate:
            state = .idle
            return []
        case .sliding:
            state = .idle
            return [.release]
        }
    }

    /// Stores the options. A slide or candidate whose zone is now off is released or cancelled.
    public mutating func update(options new: TrackpadOptions) -> [TrackpadAction] {
        options = new
        switch state {
        case .slideCandidate(_, let edge, _, _):
            if !enabled(edge) { state = .blocked }
            return []
        case .tapCandidate(_, let corner, _, _, _, _):
            if !enabled(corner) { state = .blocked }
            return []
        case .sliding(_, let edge, _):
            if !enabled(edge) {
                state = .blocked
                return [.release]
            }
            return []
        case .idle, .blocked:
            return []
        }
    }

    /// Releases a slide and forgets everything.
    public mutating func reset() -> [TrackpadAction] {
        let released = isSliding
        state = .idle
        return released ? [.release] : []
    }

    private func enabled(_ edge: TrackpadEdge) -> Bool {
        edge == .right ? options.volume : options.brightness
    }

    private func enabled(_ corner: TrackpadCorner) -> Bool {
        corner == .topLeft ? options.tapPlayPause : options.tapMute
    }
}
