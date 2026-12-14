import Foundation

public enum TrackpadEdge: Sendable, Equatable { case left, right }
public enum TrackpadCorner: Sendable, Equatable { case topLeft, topRight }
public enum TrackpadZone: Sendable, Equatable { case edge(TrackpadEdge), corner(TrackpadCorner) }

/// Hit testing in normalized trackpad space: x 0 (left) to 1 (right), y 0 (nearest the user) to 1 (nearest the keyboard).
public enum TrackpadEdgeZones {
    /// The ends of an edge strip where no slide starts, so a corner tap and an edge slide never overlap.
    public static let endDeadZone = 0.12
    public static let cornerSize = 0.12

    /// The zone a point is in, corners first, then edges. Bounds are inclusive, except that the corner starts just above y = 1 - cornerSize.
    public static func zone(x: Double, y: Double, edgeWidth: Double) -> TrackpadZone? {
        guard x.isFinite, y.isFinite else { return nil }
        let top = 1 - cornerSize
        // Strictly above the edge strip's top, so the one shared line (y = 0.88) belongs to the edge.
        if y > top {
            if x <= cornerSize { return .corner(.topLeft) }
            if x >= 1 - cornerSize { return .corner(.topRight) }
        }
        guard y >= endDeadZone, y <= 1 - endDeadZone else { return nil }
        if x >= 1 - edgeWidth { return .edge(.right) }
        if x <= edgeWidth { return .edge(.left) }
        return nil
    }

    /// The same, but nil for a zone whose toggle is off.
    public static func zone(x: Double, y: Double, options: TrackpadOptions) -> TrackpadZone? {
        guard let zone = zone(x: x, y: y, edgeWidth: options.edgeWidth) else { return nil }
        switch zone {
        case .edge(.right): return options.volume ? zone : nil
        case .edge(.left): return options.brightness ? zone : nil
        case .corner(.topLeft): return options.tapPlayPause ? zone : nil
        case .corner(.topRight): return options.tapMute ? zone : nil
        }
    }
}
