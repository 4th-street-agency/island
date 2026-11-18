import CoreGraphics
import Testing
@testable import IslandCore

@Suite("Edge trigger") struct EdgeTriggerTests {
    /// The MacBook's full and visible frames.
    private static let frame = CGRect(x: 0, y: 0, width: 1736, height: 1133)
    private static let visible = CGRect(x: 0, y: 0, width: 1736, height: 1088)
    private static let covering = CGRect(x: 1736, y: -200, width: 2560, height: 1440)

    private static func spans(visible: CGRect = visible, others: [CGRect] = []) -> [EdgeSide: [ClosedRange<CGFloat>]] {
        EdgeTrigger.spans(frame: frame, visible: visible, others: others)
    }

    @Test func aloneBothSidesTrigger() {
        let spans = Self.spans()
        #expect(spans[.left] == [0...1088])
        #expect(spans[.right] == [0...1088])
    }

    @Test func sharedEdgeDoesNotTrigger() {
        let spans = Self.spans(others: [Self.covering])
        #expect(spans[.right] == [])
        #expect(spans[.left] == [0...1088])
    }

    @Test func partialOverlapKeepsTheRest() {
        let spans = Self.spans(others: [CGRect(x: 1736, y: 600, width: 1000, height: 800)])
        #expect(spans[.right] == [0...599])
    }

    @Test func otherOnTheLeft() {
        let spans = Self.spans(others: [CGRect(x: -2560, y: 0, width: 2560, height: 1440)])
        #expect(spans[.left] == [])
        #expect(spans[.right] == [0...1088])
    }

    @Test func dockSideDoesNotTrigger() {
        let spans = Self.spans(visible: CGRect(x: 80, y: 0, width: 1656, height: 1088))
        #expect(spans[.left] == [])
        #expect(spans[.right] == [0...1088])
    }

    @Test func notTouchingIsIgnored() {
        let spans = Self.spans(others: [CGRect(x: 1800, y: 0, width: 100, height: 100)])
        #expect(spans[.right] == [0...1088])
    }

    @Test func sideAt() {
        let alone = Self.spans()
        #expect(EdgeTrigger.side(at: CGPoint(x: 0, y: 500), frame: Self.frame, spans: alone) == .left)
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 500), frame: Self.frame, spans: alone) == .right)
        #expect(EdgeTrigger.side(at: CGPoint(x: 3, y: 500), frame: Self.frame, spans: alone) == nil)
        // In the menu bar, above the visible frame.
        #expect(EdgeTrigger.side(at: CGPoint(x: 0, y: 1100), frame: Self.frame, spans: alone) == nil)

        let shared = Self.spans(others: [Self.covering])
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 500), frame: Self.frame, spans: shared) == nil)
    }

    @Test func anotherScreensPointerIsNotAPush() {
        let neighbor = CGRect(x: 1736, y: 400, width: 2560, height: 1440)
        let spans = Self.spans(others: [neighbor])
        // Far to the right, on the neighbor.
        #expect(EdgeTrigger.side(at: CGPoint(x: 3000, y: 300), frame: Self.frame, spans: spans) == nil)
        // Far to the left of the frame.
        #expect(EdgeTrigger.side(at: CGPoint(x: -3000, y: 300), frame: Self.frame, spans: spans) == nil)
        // Beyond the frame vertically.
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 2000), frame: Self.frame, spans: Self.spans()) == nil)
    }

    @Test func neighborsBoundaryRowIsNotAPush() {
        let neighbor = CGRect(x: 1736, y: 400, width: 2560, height: 1440)
        let spans = Self.spans(others: [neighbor])
        #expect(spans[.right] == [0...399])
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 400), frame: Self.frame, spans: spans) == nil)
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 399), frame: Self.frame, spans: spans) == .right)

        let below = CGRect(x: 1736, y: -500, width: 2560, height: 800)
        let belowSpans = Self.spans(others: [below])
        #expect(belowSpans[.right] == [301...1088])
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 300), frame: Self.frame, spans: belowSpans) == nil)
    }

    @Test func midRangeSplitLeavesAGap() {
        let other = CGRect(x: 1736, y: 300, width: 600, height: 200)
        let spans = Self.spans(others: [other])
        #expect(spans[.right] == [0...299, 501...1088])
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 300), frame: Self.frame, spans: spans) == nil)
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 500), frame: Self.frame, spans: spans) == nil)
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 299), frame: Self.frame, spans: spans) == .right)
        #expect(EdgeTrigger.side(at: CGPoint(x: 1735, y: 501), frame: Self.frame, spans: spans) == .right)
    }

    @Test func abuttingNeighborsLeaveNoZeroWidthSpan() {
        let a = CGRect(x: 1736, y: 0, width: 600, height: 300)
        let b = CGRect(x: 1736, y: 300, width: 600, height: 300)
        let spans = Self.spans(others: [a, b])
        #expect(spans[.right] == [601...1088])
        for range in spans[.right] ?? [] { #expect(range.lowerBound < range.upperBound) }
    }

    @Test func rightDockInsetDropsTheRightSide() {
        let spans = Self.spans(visible: CGRect(x: 0, y: 0, width: 1656, height: 1088))
        #expect(spans[.right] == [])
        #expect(spans[.left] == [0...1088])
    }
}

@Suite("Edge push") struct EdgePushTests {
    /// A push that has already arrived on `side`, the arriving move not counting.
    private static func arrived(_ side: EdgeSide = .left) -> EdgePush {
        var push = EdgePush()
        _ = push.moved(on: side, deltaX: side == .left ? -1 : 1, buttonsDown: false)
        return push
    }

    @Test func arrivalDoesNotCount() {
        var push = EdgePush()
        do { let hit = push.moved(on: .left, deltaX: -251, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: -16, buttonsDown: false); #expect(hit) }
    }

    @Test func opensAtThreshold() {
        var push = Self.arrived()
        for _ in 0..<3 { let hit = push.moved(on: .left, deltaX: -5, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: -1, buttonsDown: false); #expect(hit) }
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
    }

    @Test func rightIsPositive() {
        var right = Self.arrived(.right)
        do { let hit = right.moved(on: .right, deltaX: 16, buttonsDown: false); #expect(hit) }
        var left = Self.arrived(.left)
        do { let hit = left.moved(on: .left, deltaX: 16, buttonsDown: false); #expect(!hit) }
    }

    @Test func leavingResets() {
        var push = Self.arrived()
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: nil, deltaX: -10, buttonsDown: false); #expect(!hit) }
        _ = push.moved(on: .left, deltaX: -1, buttonsDown: false)
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
    }

    @Test func switchingSidesArmsAgain() {
        var push = Self.arrived(.left)
        do { let hit = push.moved(on: .right, deltaX: 40, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .right, deltaX: 16, buttonsDown: false); #expect(hit) }
    }

    @Test func inwardRelease() {
        var push = Self.arrived()
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: 4, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }

        var slight = Self.arrived()
        do { let hit = slight.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
        do { let hit = slight.moved(on: .left, deltaX: 3, buttonsDown: false); #expect(!hit) }
        do { let hit = slight.moved(on: .left, deltaX: -6, buttonsDown: false); #expect(hit) }
    }

    @Test func buttonsDownNeverOpens() {
        var push = Self.arrived()
        do { let hit = push.moved(on: .left, deltaX: -20, buttonsDown: true); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: -10, buttonsDown: false); #expect(!hit) }
    }

    @Test func pushAfterADragNeedsTheEdgeLeftFirst() {
        var push = Self.arrived()
        do { let hit = push.moved(on: .left, deltaX: -20, buttonsDown: true); #expect(!hit) }
        #expect(push.held)
        do { let hit = push.moved(on: .left, deltaX: -30, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: .left, deltaX: -30, buttonsDown: false); #expect(!hit) }

        _ = push.moved(on: nil, deltaX: 0, buttonsDown: false)
        #expect(!push.held)
        _ = push.moved(on: .left, deltaX: -1, buttonsDown: false)
        do { let hit = push.moved(on: .left, deltaX: -16, buttonsDown: false); #expect(hit) }
    }

    @Test func dragThatArrivesOnTheEdgeHolds() {
        var push = EdgePush()
        do { let hit = push.moved(on: .left, deltaX: -40, buttonsDown: true); #expect(!hit) }
        #expect(push.held)
        do { let hit = push.moved(on: .left, deltaX: -40, buttonsDown: false); #expect(!hit) }
    }

    @Test func buttonsDownKeepsAnExistingHold() {
        var push = Self.arrived()
        push.hold()
        do { let hit = push.moved(on: .left, deltaX: -20, buttonsDown: true); #expect(!hit) }
        #expect(push.held)
    }

    @Test func buttonsDownOffTheEdgeClearsTheHold() {
        var push = Self.arrived()
        push.hold()
        do { let hit = push.moved(on: nil, deltaX: -20, buttonsDown: true); #expect(!hit) }
        #expect(!push.held)
    }

    @Test func slightInwardKeepsTheHold() {
        var push = Self.arrived()
        push.hold()
        do { let hit = push.moved(on: .left, deltaX: 3, buttonsDown: false); #expect(!hit) }
        #expect(push.held)
        do { let hit = push.moved(on: .left, deltaX: -40, buttonsDown: false); #expect(!hit) }
    }

    @Test func freshPushFiresAgainAfterAnInwardRelease() {
        var push = Self.arrived()
        push.hold()
        _ = push.moved(on: .left, deltaX: 4, buttonsDown: false)
        #expect(!push.held)
        do { let hit = push.moved(on: .left, deltaX: -16, buttonsDown: false); #expect(hit) }
    }

    @Test func holdAfterClose() {
        var push = Self.arrived()
        push.hold()
        #expect(push.held)
        do { let hit = push.moved(on: .left, deltaX: -40, buttonsDown: false); #expect(!hit) }
        do { let hit = push.moved(on: nil, deltaX: -1, buttonsDown: false); #expect(!hit) }
        #expect(!push.held)
        _ = push.moved(on: .left, deltaX: -1, buttonsDown: false)
        do { let hit = push.moved(on: .left, deltaX: -16, buttonsDown: false); #expect(hit) }

        var inward = Self.arrived()
        inward.hold()
        _ = inward.moved(on: .left, deltaX: 4, buttonsDown: false)
        #expect(!inward.held)
    }
}

@Suite("Edge trigger rest rail rules") struct EdgeTriggerRestTests {
    private static let free: [EdgeSide: [ClosedRange<CGFloat>]] = [.left: [0...1093], .right: []]
    private static let none: [EdgeSide: [ClosedRange<CGFloat>]] = [.left: [], .right: []]

    @Test func hasFreeEdgeFollowsTheSpans() {
        #expect(EdgeTrigger.hasFreeEdge(Self.free))
        #expect(!EdgeTrigger.hasFreeEdge(Self.none))
        #expect(!EdgeTrigger.hasFreeEdge([:]))
    }

    @Test func railAlwaysWantedWithoutATopIsland() {
        #expect(EdgeTrigger.wantsRail(islandOnTop: false, spans: Self.free))
        #expect(EdgeTrigger.wantsRail(islandOnTop: false, spans: Self.none))
        #expect(EdgeTrigger.wantsRail(islandOnTop: false, spans: [:]))
    }

    @Test func topIslandDisplayWantsARailOnlyForAFreeEdge() {
        #expect(EdgeTrigger.wantsRail(islandOnTop: true, spans: Self.free))
        #expect(!EdgeTrigger.wantsRail(islandOnTop: true, spans: Self.none))
        #expect(!EdgeTrigger.wantsRail(islandOnTop: true, spans: [:]))
    }

    @Test func restRailHidesOnATopDisplay() {
        #expect(EdgeTrigger.hidesRest(islandOnTop: true, tabbed: false, spans: Self.none))
        #expect(EdgeTrigger.hidesRest(islandOnTop: true, tabbed: true, spans: Self.free))
    }

    @Test func tabHidesWhileAFreeEdgeCanBePushed() {
        #expect(EdgeTrigger.hidesRest(islandOnTop: false, tabbed: true, spans: Self.free))
        #expect(!EdgeTrigger.hidesRest(islandOnTop: false, tabbed: true, spans: Self.none))
    }

    @Test func ringsRailShowsWithoutATopIsland() {
        #expect(!EdgeTrigger.hidesRest(islandOnTop: false, tabbed: false, spans: Self.free))
    }
}

@Suite("Edge trigger whole sides") struct EdgeTriggerWholeSidesTests {
    /// Isaac's setup (any display edge, 2026-11-18): the Studio Display with the MacBook joined on its left.
    private static let studio = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    private static let studioVisible = CGRect(x: 0, y: 0, width: 2560, height: 1415)
    private static let macbook = CGRect(x: -1736, y: 0, width: 1736, height: 1133)

    private static func whole(others: [CGRect]) -> [EdgeSide: [ClosedRange<CGFloat>]] {
        let spans = EdgeTrigger.spans(frame: studio, visible: studioVisible, others: others)
        return EdgeTrigger.wholeSides(spans, frame: studio, others: others)
    }

    @Test func joinedSideLosesItsPartialSpan() {
        let partial = EdgeTrigger.spans(frame: Self.studio, visible: Self.studioVisible, others: [Self.macbook])
        #expect(partial[.left] == [1134...1415])
        let whole = Self.whole(others: [Self.macbook])
        #expect(whole[.left] == [])
        #expect(whole[.right] == [0...1415])
    }

    @Test func cornerTouchOnlyLeavesTheSide() {
        let diagonal = CGRect(x: -1000, y: -800, width: 1000, height: 800)
        // `spans` itself widens a cut by a point, so the left side starts at 1; the rule must not empty it.
        let partial = EdgeTrigger.spans(frame: Self.studio, visible: Self.studioVisible, others: [diagonal])
        let whole = Self.whole(others: [diagonal])
        #expect(whole == partial)
        #expect(whole[.left] == [1...1415])
        #expect(whole[.right] == [0...1415])
    }

    @Test func noOthersLeavesSpansUnchanged() {
        let spans = EdgeTrigger.spans(frame: Self.studio, visible: Self.studioVisible, others: [])
        #expect(EdgeTrigger.wholeSides(spans, frame: Self.studio, others: []) == spans)
    }

    @Test func rightNeighbourEmptiesTheRightSide() {
        let right = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
        let whole = Self.whole(others: [right])
        #expect(whole[.right] == [])
        #expect(whole[.left] == [0...1415])
    }
}
