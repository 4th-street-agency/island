import CoreGraphics
import Foundation

/// Which edge of its screen the rail lives on (rail drag, Isaac 2026-11-11: "either edge").
public enum EdgeSide: String, CaseIterable, Sendable {
    case left, right
}

/// Where the island sits on a display (Edge Rail step 2, 2026-11-10): "Top" is the notch pill, "Right edge" and
/// "Left edge" the rail (the left edge joined with dragging the tab, Isaac 2026-11-11).
public enum IslandPlacement: String, CaseIterable, Sendable {
    case top
    case leftEdge = "left"
    case rightEdge = "right"

    public init(edge: EdgeSide) {
        self = edge == .left ? .leftEdge : .rightEdge
    }

    /// The edge the rail lives on; nil for Top.
    public var edgeSide: EdgeSide? {
        switch self {
        case .top: nil
        case .leftEdge: .left
        case .rightEdge: .right
        }
    }

    /// A camera gap under this many points is a native Dynamic Island (59 pt on Isaac's Mac17,10); a notch is wider.
    public static let nativeIslandGapLimit: CGFloat = 100

    /// Right edge on a built-in display whose camera gap is under `nativeIslandGapLimit`, so the rail sits beside the
    /// system's own island; Top for notches, external displays and plain screens (no gap).
    public static func `default`(isBuiltIn: Bool, cameraGap: CGFloat?) -> IslandPlacement {
        hasNativeIsland(isBuiltIn: isBuiltIn, cameraGap: cameraGap) ? .rightEdge : .top
    }

    /// Whether a display has a native Dynamic Island: built in, with a camera gap above zero and under
    /// `nativeIslandGapLimit`. A gap of zero or less is not a camera housing. The default placement and the menu bar
    /// items (which drop what that island shows, Isaac 2026-11-10) both ask this.
    public static func hasNativeIsland(isBuiltIn: Bool, cameraGap: CGFloat?) -> Bool {
        guard isBuiltIn, let gap = cameraGap, gap > 0 else { return false }
        return gap < nativeIslandGapLimit
    }
}

/// `PrefKey.placements`: one placement per display UUID, stored as `UUID=right,UUID=top`. Entries that do not parse
/// are dropped, and `encode` sorts by UUID so the string is stable.
public enum PlacementStore {
    public static func decode(_ stored: String) -> [String: IslandPlacement] {
        var map: [String: IslandPlacement] = [:]
        for entry in stored.split(separator: ",") {
            let parts = entry.split(separator: "=", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, let placement = IslandPlacement(rawValue: String(parts[1])) else { continue }
            map[String(parts[0])] = placement
        }
        return map
    }

    public static func encode(_ map: [String: IslandPlacement]) -> String {
        map.keys.sorted().map { "\($0)=\(map[$0]!.rawValue)" }.joined(separator: ",")
    }

    /// The chosen placement for a display, else the default for what kind of display it is.
    public static func placement(for uuid: String, stored: String, isBuiltIn: Bool, cameraGap: CGFloat?) -> IslandPlacement {
        decode(stored)[uuid] ?? .default(isBuiltIn: isBuiltIn, cameraGap: cameraGap)
    }

    public static func setting(_ placement: IslandPlacement, for uuid: String, in stored: String) -> String {
        var map = decode(stored)
        map[uuid] = placement
        return encode(map)
    }
}

/// `PrefKey.edgeAnchors`: where the rail's handle sits on each display, as a 0 to 1 fraction of the visible frame's
/// height from its top, stored as `UUID=0.42,UUID=0.5` (rail drag, Isaac 2026-11-11). Parsed as `PlacementStore`
/// parses placements: entries that do not parse are dropped, values are clamped to 0 through 1, and `encode` sorts by
/// UUID and keeps four places so the string is stable. A value that is not finite is never kept: it is dropped when
/// read and stored as the middle when written (stress test of main, 2026-11-11).
public enum EdgeAnchorStore {
    public static let defaultAnchor: CGFloat = 0.5

    public static func decode(_ stored: String) -> [String: CGFloat] {
        var map: [String: CGFloat] = [:]
        for entry in stored.split(separator: ",") {
            let parts = entry.split(separator: "=", omittingEmptySubsequences: false)
            guard parts.count == 2, !parts[0].isEmpty, let value = Double(parts[1]), value.isFinite else { continue }
            map[String(parts[0])] = clamped(CGFloat(value))
        }
        return map
    }

    public static func encode(_ map: [String: CGFloat]) -> String {
        map.keys.sorted().map { "\($0)=\(Double((clamped(map[$0]!) * 10_000).rounded() / 10_000))" }.joined(separator: ",")
    }

    /// The stored height for a display, else the middle.
    public static func anchor(for uuid: String, stored: String) -> CGFloat {
        decode(stored)[uuid] ?? defaultAnchor
    }

    public static func setting(_ anchor: CGFloat, for uuid: String, in stored: String) -> String {
        var map = decode(stored)
        map[uuid] = clamped(anchor)
        return encode(map)
    }

    private static func clamped(_ value: CGFloat) -> CGFloat { value.isFinite ? min(max(value, 0), 1) : defaultAnchor }
}
