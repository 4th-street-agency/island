import Foundation

/// The timing of the edge rail's parts, in seconds from the start of a move (rail rings design, 2026-11-13). The
/// springs themselves live in `IslandMotion`; these are when each part starts.
public enum EdgeRailMotion {
    /// The tools fade out before the body shrinks back.
    public static let toolsOut: TimeInterval = 0.12
    /// The body waits this long after the tools leave before it starts to shrink.
    public static let shrinkDelay: TimeInterval = 0.12
    /// A close has settled this long after it starts (about 0.49 s): the tools' fade, the wait, then `railClose`
    /// within 1% of its travel. The ring rows wait for it before taking a new set (final review of feat/rail-rings,
    /// 2026-11-16).
    public static let closeSettled: TimeInterval = toolsOut + shrinkDelay + IslandMotion.railClose.settleTime
    /// The divider between the ring tools and the rest comes in here.
    public static let dividerIn: TimeInterval = 0.18
    /// The first tool comes in here, the rest follow at `stagger` steps.
    public static let toolsIn: TimeInterval = 0.21
    public static let stagger: TimeInterval = 0.03
    /// Tool content scales up from this and unblurs from `contentBlur`.
    public static let contentScale: CGFloat = 0.86
    public static let contentBlur: CGFloat = 6

    /// When the tool at `index` comes in, counted from the start of the body's growth.
    public static func toolDelay(_ index: Int) -> TimeInterval {
        toolsIn + stagger * TimeInterval(index)
    }
}
