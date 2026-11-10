import CoreGraphics
import Foundation

/// Where the island sits on a display (Edge Rail step 2, 2026-11-10): "Top" is the notch pill, "Right edge" the rail.
public enum IslandPlacement: String, CaseIterable, Sendable {
    case top
    case rightEdge = "right"

    /// A camera gap under this many points is a native Dynamic Island (59 pt on Isaac's Mac17,10); a notch is wider.
    public static let nativeIslandGapLimit: CGFloat = 100

    /// Right edge on a built-in display whose camera gap is under `nativeIslandGapLimit`, so the rail sits beside the
    /// system's own island; Top for notches, external displays and plain screens (no gap).
    public static func `default`(isBuiltIn: Bool, cameraGap: CGFloat?) -> IslandPlacement {
        guard isBuiltIn, let gap = cameraGap, gap < nativeIslandGapLimit else { return .top }
        return .rightEdge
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
