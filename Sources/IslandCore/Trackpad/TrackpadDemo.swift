import Foundation

/// One thing the settings demo shows a finger doing.
public enum TrackpadDemoMove: Equatable, Sendable {
    case slide(TrackpadEdge)
    case press(TrackpadCorner)
}

/// One instant of the demo, in normalized trackpad space (x 0 left to 1 right, y 0 near the user to 1 far, so y is up).
/// `press` runs 0 to 1, `armed` is true from the end of the press until the finger lifts.
public struct TrackpadDemoFrame: Equatable, Sendable {
    public var move: TrackpadDemoMove?
    public var x: Double
    public var y: Double
    public var press: Double
    public var armed: Bool
    public var visible: Bool

    public init(move: TrackpadDemoMove?, x: Double, y: Double, press: Double, armed: Bool, visible: Bool) {
        self.move = move
        self.x = x
        self.y = y
        self.press = press
        self.armed = armed
        self.visible = visible
    }

    static let hidden = TrackpadDemoFrame(move: nil, x: 0.5, y: 0.5, press: 0, armed: false, visible: false)
}

/// A looping script of the enabled gestures: press, then slide an edge or hold a corner, lift, pause. Pure, so the
/// view only draws what `frame(at:)` says.
public struct TrackpadDemoScript: Sendable {
    public static let pressTime = 0.45
    public static let slideTime = 0.9
    public static let holdTime = 0.35
    public static let liftTime = 0.25
    public static let gapTime = 0.35

    static let slideStartY = 0.3
    static let slideEndY = 0.7

    public let options: TrackpadOptions
    /// The enabled moves, in order: right, left, top left, top right.
    public let moves: [TrackpadDemoMove]

    public init(options: TrackpadOptions) {
        self.options = options
        var moves: [TrackpadDemoMove] = []
        if options.volume { moves.append(.slide(.right)) }
        if options.brightness { moves.append(.slide(.left)) }
        if options.tapPlayPause { moves.append(.press(.topLeft)) }
        if options.tapMute { moves.append(.press(.topRight)) }
        self.moves = moves
    }

    static func duration(of move: TrackpadDemoMove) -> TimeInterval {
        switch move {
        case .slide: return pressTime + slideTime + liftTime + gapTime
        case .press: return pressTime + holdTime + liftTime + gapTime
        }
    }

    /// The whole loop, 0 when nothing is enabled.
    public var cycle: TimeInterval { moves.reduce(0) { $0 + Self.duration(of: $1) } }

    public func frame(at time: TimeInterval) -> TrackpadDemoFrame {
        let cycle = self.cycle
        guard cycle > 0, time.isFinite else { return .hidden }
        var t = time.truncatingRemainder(dividingBy: cycle)
        if t < 0 { t += cycle }
        for move in moves {
            let length = Self.duration(of: move)
            if t < length { return frame(of: move, at: t) }
            t -= length
        }
        return .hidden
    }

    /// The first move at full press, armed, mid slide. What Reduce Motion shows.
    public var staticFrame: TrackpadDemoFrame {
        guard let move = moves.first else { return .hidden }
        let start = position(of: move, slide: 0.5)
        return TrackpadDemoFrame(move: move, x: start.x, y: start.y, press: 1, armed: true, visible: true)
    }

    /// The zone a move uses, in the same normalized space.
    public static func zoneRect(_ move: TrackpadDemoMove, edgeWidth: Double) -> (x: Double, y: Double, width: Double, height: Double) {
        let corner = TrackpadEdgeZones.cornerSize
        switch move {
        case .slide(.right): return (1 - edgeWidth, 0, edgeWidth, 1)
        case .slide(.left): return (0, 0, edgeWidth, 1)
        case .press(.topLeft): return (0, 1 - corner, corner, corner)
        case .press(.topRight): return (1 - corner, 1 - corner, corner, corner)
        }
    }

    private func position(of move: TrackpadDemoMove, slide: Double) -> (x: Double, y: Double) {
        let corner = TrackpadEdgeZones.cornerSize
        switch move {
        case .slide(.right):
            return (1 - options.edgeWidth / 2, Self.slideStartY + (Self.slideEndY - Self.slideStartY) * slide)
        case .slide(.left):
            return (options.edgeWidth / 2, Self.slideStartY + (Self.slideEndY - Self.slideStartY) * slide)
        case .press(.topLeft): return (corner / 2, 1 - corner / 2)
        case .press(.topRight): return (1 - corner / 2, 1 - corner / 2)
        }
    }

    private func frame(of move: TrackpadDemoMove, at t: TimeInterval) -> TrackpadDemoFrame {
        func make(_ slide: Double, press: Double, armed: Bool, visible: Bool = true) -> TrackpadDemoFrame {
            let p = position(of: move, slide: slide)
            return TrackpadDemoFrame(move: move, x: p.x, y: p.y, press: press, armed: armed, visible: visible)
        }
        var local = t
        if local < Self.pressTime {
            return make(0, press: local / Self.pressTime, armed: false)
        }
        local -= Self.pressTime
        let travel: Double
        switch move {
        case .slide: travel = Self.slideTime
        case .press: travel = Self.holdTime
        }
        if local < travel {
            let slide: Double
            if case .slide = move { slide = local / Self.slideTime } else { slide = 0 }
            return make(slide, press: 1, armed: true)
        }
        local -= travel
        let end: Double
        if case .slide = move { end = 1 } else { end = 0 }
        if local < Self.liftTime {
            return make(end, press: 1 - local / Self.liftTime, armed: true)
        }
        return make(end, press: 0, armed: false, visible: false)
    }
}
