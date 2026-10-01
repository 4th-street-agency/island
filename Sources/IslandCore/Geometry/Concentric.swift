import CoreGraphics

/// Rounded things inside the island nest concentrically in the corner they face (Isaac 2026-10-01): their corner
/// radius is the island's corner radius less their inset from that edge, so both curves share a center.
extension IslandMetrics {
    /// The concentric radius for an element `inset` in from an island corner of radius `outer`, clamped to what the
    /// element's size allows (0 up to half its shorter side).
    public static func concentricRadius(outer: CGFloat, inset: CGFloat, size: CGSize) -> CGFloat {
        max(0, min(outer - inset, min(size.width, size.height) / 2))
    }

    /// The expanded panel's padding at its sides and bottom (its content's inset from the bottom corners).
    public static let panelInset: CGFloat = 16
    /// The drop zone's padding around its two tiles.
    public static let dropZoneInset: CGFloat = 8

    /// A square tile at the leading end of a capsule (the compact and pill Now Playing artwork), placed from the
    /// capsule's top-leading corner.
    public struct ArtworkTile: Equatable, Sendable {
        public var leading: CGFloat
        public var top: CGFloat
        public var size: CGFloat
        public var radius: CGFloat

        public init(leading: CGFloat, top: CGFloat, size: CGFloat, radius: CGFloat) {
            self.leading = leading
            self.top = top
            self.size = size
            self.radius = radius
        }
    }

    /// Floating, both leading corners are the capsule's semicircular end, and a square inset evenly from a
    /// semicircle is concentric only as a circle, so the artwork is round (inset 3.5, as before).
    /// Notch style, the top is flush with the screen edge and only the bottom corner is round. The same even inset
    /// would again make a circle, so the tile sits 6 pt in from the leading and bottom edges (concentric with the
    /// bottom corner: radius = bottom radius - 6) but only 3 pt below the flush top, which makes it taller than twice
    /// that radius: a rounded square, with the same radius on all four corners so it reads as one shape.
    public var capsuleArtwork: ArtworkTile {
        let height = capsuleHeight
        let outer = corners(for: .compact).bottom
        let inset: CGFloat = isNotchStyle ? 6 : 3.5
        let top: CGFloat = isNotchStyle ? 3 : 3.5
        let size = height - inset - top
        let radius = Self.concentricRadius(outer: outer, inset: inset, size: CGSize(width: size, height: size))
        return ArtworkTile(leading: inset, top: top, size: size, radius: radius)
    }

    /// The panel's cards (Now Playing, Timer, Breaks, the tray's AirDrop tile) reach its bottom corners, the same
    /// 32 pt in both styles.
    public static var panelCardRadius: CGFloat {
        concentricRadius(outer: panelBottomRadius, inset: panelInset, size: CGSize(width: 1000, height: 1000))
    }

    /// The drop zone's two tiles: their top corners face the island's top corners, their bottom ones the bottom
    /// corners. In notch style the top is flush and the tiles start below the notch, nowhere near a top corner, so
    /// they take the bottom's value and read as one shape.
    public var dropZoneTileRadii: IslandCorners {
        let shape = corners(for: .dropZone)
        let big = CGSize(width: 1000, height: 1000)
        let bottom = Self.concentricRadius(outer: shape.bottom, inset: Self.dropZoneInset, size: big)
        let top = isNotchStyle ? bottom : Self.concentricRadius(outer: shape.top, inset: Self.dropZoneInset, size: big)
        return IslandCorners(top: top, bottom: bottom)
    }
}
