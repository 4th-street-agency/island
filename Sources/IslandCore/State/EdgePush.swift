import CoreGraphics

/// A push against a free screen edge that opens the edge rail (edge trigger design, 2026-11-17). While the pointer is
/// pinned at the edge macOS keeps reporting `deltaX` for every move, so the outward deltas are summed: 16 pt or more
/// is a push. The move that arrives on the edge can carry a huge delta from the swing that got there, so it only arms
/// the push and adds nothing. Moving 4 pt back inward starts over. Pure: the rail controller feeds it each mouse move.
public struct EdgePush: Equatable, Sendable {
    /// Outward travel that counts as a push.
    public static let threshold: CGFloat = 16
    /// Inward travel that starts the push over and lets go of a hold.
    public static let release: CGFloat = 4

    /// After a close the rail does not reopen under the push that is still going: held until the pointer leaves the
    /// edge or moves `release` inward, like `EdgeDwellGate`.
    public private(set) var held = false
    private var lastSide: EdgeSide?
    private var outward: CGFloat = 0
    private var inward: CGFloat = 0

    public init() {}

    /// Holds until the pointer leaves the edge or moves `release` inward.
    public mutating func hold() {
        held = true
        resetSums()
    }

    /// The pointer moved on `side` (nil when it is not pushing against a free edge): true exactly once, on the move that
    /// brings the outward sum to `threshold`.
    public mutating func moved(on side: EdgeSide?, deltaX: CGFloat, buttonsDown: Bool) -> Bool {
        if buttonsDown {
            // A drag that touched the edge is not a push: hold until the pointer leaves or moves `release` inward.
            lastSide = side
            resetSums()
            held = side != nil
            return false
        }
        guard let side else {
            lastSide = nil
            held = false
            resetSums()
            return false
        }
        let arrived = side != lastSide
        lastSide = side
        guard !arrived else {
            resetSums()
            return false
        }
        let travel = side == .left ? -deltaX : deltaX
        if travel < 0 {
            inward -= travel
            if inward >= Self.release {
                held = false
                resetSums()
            }
            return false
        }
        let before = outward
        outward += travel
        return !held && before < Self.threshold && outward >= Self.threshold
    }

    private mutating func resetSums() {
        outward = 0
        inward = 0
    }
}
