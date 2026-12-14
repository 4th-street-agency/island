import Foundation

public enum TrackpadEdge: Sendable, Equatable { case left, right }
public enum TrackpadCorner: Sendable, Equatable { case topLeft, topRight }

/// Where a finger landed: the edge band it is in, the corner square it is in, either, both or neither. A landing in
/// both (the band runs through the corner square) may become either gesture: a tap if it lifts as one, a slide if it
/// moves along the edge.
public struct TrackpadLanding: Equatable, Sendable {
    public var edge: TrackpadEdge?
    public var corner: TrackpadCorner?

    public init(edge: TrackpadEdge? = nil, corner: TrackpadCorner? = nil) {
        self.edge = edge
        self.corner = corner
    }
}

/// Hit testing in normalized trackpad space: x 0 (left) to 1 (right), y 0 (nearest the user) to 1 (nearest the keyboard).
public enum TrackpadEdgeZones {
    public static let cornerSize = 0.12

    /// The edge band (its full height, `edgeWidth` wide, bounds inclusive) and the top corner square (`cornerSize`
    /// wide, starting just above y = 1 - cornerSize) a point is in. Real slides start at the very ends of an edge, so
    /// the band has no dead zone at either end (2026-12-13).
    public static func landing(x: Double, y: Double, edgeWidth: Double) -> TrackpadLanding {
        guard x.isFinite, y.isFinite else { return TrackpadLanding() }
        var landing = TrackpadLanding()
        if x >= 1 - edgeWidth {
            landing.edge = .right
        } else if x <= edgeWidth {
            landing.edge = .left
        }
        if y > 1 - cornerSize {
            if x <= cornerSize {
                landing.corner = .topLeft
            } else if x >= 1 - cornerSize {
                landing.corner = .topRight
            }
        }
        return landing
    }

    /// The same, without an edge or corner whose toggle is off.
    public static func landing(x: Double, y: Double, options: TrackpadOptions) -> TrackpadLanding {
        var landing = landing(x: x, y: y, edgeWidth: options.edgeWidth)
        switch landing.edge {
        case .right?: if !options.volume { landing.edge = nil }
        case .left?: if !options.brightness { landing.edge = nil }
        case nil: break
        }
        switch landing.corner {
        case .topLeft?: if !options.tapPlayPause { landing.corner = nil }
        case .topRight?: if !options.tapMute { landing.corner = nil }
        case nil: break
        }
        return landing
    }
}
