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
    /// The child circle pinching off the island's right end (ratio 0.6, one soft overshoot like the iPhone's) and
    /// merging back into it (the peek close spring, settling without a bounce worth seeing).
    public static let split = SpringSpec(stiffness: 220, damping: 18)
    public static let merge = SpringSpec(stiffness: 250, damping: 25)

    /// The demo uses 1.075 on a 40 px island; at menu bar size that reads large.
    public static let hoverScale: Double = 1.06
    public static let pressScale: Double = 0.94
    public static let peekContentDelay: Double = 0.05

    /// Which spring carries a change of child: a new child (or a swap) splits out, no child merges back.
    public static func childSpring(from old: String?, to new: String?) -> SpringSpec {
        new == nil ? merge : split
    }

    /// Which spring carries the island from one shape to the next.
    public static func spring(from old: IslandShapeKind, to new: IslandShapeKind) -> SpringSpec {
        switch (old, new) {
        case (_, .expanded): return expand
        case (.expanded, _): return collapse
        case (_, .dropZone): return peekOpen
        case (.dropZone, _): return peekClose
        case (_, .peek): return peekOpen
        case (.peek, _): return peekClose
        case (_, .idle): return shrink
        default: return grow
        }
    }
}
