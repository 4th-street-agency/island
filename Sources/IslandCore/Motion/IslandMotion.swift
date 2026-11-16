import Foundation

/// Every spring the island uses.
///
/// Values come from Alcove's public web demo (tryalcove.com, September 2026). The demo has no expanded
/// panel, so `expand` and `collapse` are ours, kept in the same family (damping ratio 0.78 and 0.89).
public enum IslandMotion {
    public static let grow = SpringSpec(stiffness: 150, damping: 20)
    public static let shrink = SpringSpec(stiffness: 150, damping: 16)
    public static let peekOpen = SpringSpec(stiffness: 250, damping: 21)
    public static let peekClose = SpringSpec(stiffness: 250, damping: 25)
    public static let expand = SpringSpec(stiffness: 200, damping: 22)
    public static let collapse = SpringSpec(stiffness: 250, damping: 28)
    public static let hoverIn = SpringSpec(stiffness: 250, damping: 14)
    public static let hoverOut = SpringSpec(stiffness: 200, damping: 20)
    public static let pressRelease = SpringSpec(stiffness: 160, damping: 18)
    public static let contentIn = SpringSpec(stiffness: 150, damping: 14)
    public static let contentOut = SpringSpec(stiffness: 250, damping: 25)
    /// The child circle pinching off the island's right end and merging back into it. Softened in round 8
    /// (from 220/18, which separated in about 0.15 s): the split separates at about 0.25 s, overshoots about 6% and
    /// settles by about 0.55 s (ratio 0.68); the merge is a touch firmer (ratio 0.71, settled by about 0.52 s).
    public static let split = SpringSpec(stiffness: 140, damping: 16)
    public static let merge = SpringSpec(stiffness: 160, damping: 18)
    /// The edge rail opening and closing, copied from the approved prototype (rail-hover-v3.html, rail rings 2026-11-13):
    /// open is zeta 0.72 at omega 14 (about 3% overshoot), close is zeta 0.98 at omega 19 (no overshoot).
    public static let railOpen = SpringSpec(stiffness: 196, damping: 20.16)
    public static let railClose = SpringSpec(stiffness: 361, damping: 37.24)

    /// The demo uses 1.075 on a 40 px island; at menu bar size that reads large.
    public static let hoverScale: Double = 1.06
    public static let pressScale: Double = 0.94
    public static let peekContentDelay: Double = 0.05
    /// With Reduce Motion on, every spring becomes an ease this long: no overshoot, no bounce.
    public static let reducedMotionDuration: Double = 0.2

    /// Which spring carries a change of child: a new child (or a swap) splits out, no child merges back.
    public static func childSpring(from old: String?, to new: String?) -> SpringSpec {
        new == nil ? merge : split
    }

    /// Which spring carries the island from one shape to the next.
    public static func spring(from old: IslandShapeKind, to new: IslandShapeKind) -> SpringSpec {
        switch (old, new) {
        case (_, .expanded): return expand
        case (.expanded, _): return collapse
        case (_, .captureCard): return peekOpen
        case (.captureCard, _): return peekClose
        case (_, .dropZone): return peekOpen
        case (.dropZone, _): return peekClose
        case (_, .peek): return peekOpen
        case (.peek, _): return peekClose
        case (_, .idle): return shrink
        default: return grow
        }
    }
}
