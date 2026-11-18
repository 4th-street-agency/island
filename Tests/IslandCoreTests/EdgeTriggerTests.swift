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
        #expect(spans[.right] == [0...600])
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
}
