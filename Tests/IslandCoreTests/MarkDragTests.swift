import CoreGraphics
import Testing
@testable import IslandCore

/// The drag-to-shape code the editor and live markup share (Isaac 2026-12-21).
@Suite struct MarkDragTests {
    let a = CGPoint(x: 10, y: 10)
    let b = CGPoint(x: 50, y: 30)
    let rect = CGRect(x: 10, y: 10, width: 40, height: 20)

    func shape(_ tool: MarkTool, from: CGPoint, to: CGPoint, points: [CGPoint] = [], shift: Bool = false,
               finished: Bool = false, arrow: ArrowStyle = .straight) -> MarkShape? {
        MarkDrag.shape(tool: tool, start: from, points: points, end: to, shift: shift, finished: finished,
                       arrowStyle: arrow)
    }

    @Test func aBoxDragDrawsTheToolsShape() {
        for (from, to) in [(a, b), (b, a)] {
            #expect(shape(.rectangle, from: from, to: to) == .rectangle(rect, filled: false))
            #expect(shape(.filledRectangle, from: from, to: to) == .rectangle(rect, filled: true))
            #expect(shape(.ellipse, from: from, to: to) == .ellipse(rect))
            #expect(shape(.spotlight, from: from, to: to) == .spotlight(rect))
            #expect(shape(.blur, from: from, to: to) == .blur(rect))
            #expect(shape(.pixelate, from: from, to: to) == .pixelate(rect))
        }
    }

    @Test func shiftSquaresBoxesAndSnapsLines() {
        let end = CGPoint(x: 40, y: 10)
        #expect(shape(.rectangle, from: .zero, to: end, shift: true)
            == .rectangle(CGRect(x: 0, y: 0, width: 40, height: 40), filled: false))
        let tip = MarkGeometry.snapped45(from: .zero, to: end)
        #expect(shape(.arrow, from: .zero, to: end, shift: true)
            == .arrow(start: .zero, end: tip, bend: nil, style: .straight))
        #expect(shape(.line, from: .zero, to: end, shift: true) == .line(start: .zero, end: tip))
    }

    @Test func arrowsTakeTheirStyle() {
        #expect(shape(.arrow, from: a, to: b) == .arrow(start: a, end: b, bend: nil, style: .straight))
        #expect(shape(.arrow, from: a, to: b, arrow: .curved)
            == .arrow(start: a, end: b, bend: MarkGeometry.defaultBend(start: a, end: b), style: .curved))
    }

    @Test func strokesSmoothOnlyWhenFinished() {
        let points = [a, CGPoint(x: 30, y: 60), b]
        #expect(shape(.pencil, from: a, to: b, points: points) == .pencil(points))
        #expect(shape(.pencil, from: a, to: b, points: points, finished: true)
            == .pencil(MarkGeometry.smoothed(points)))
        #expect(shape(.pencil, from: a, to: b, points: points, shift: true, finished: true) == .pencil([a, b]))
        #expect(shape(.highlighter, from: a, to: b, points: points) == .highlighter(points))
        #expect(shape(.highlighter, from: a, to: b, points: points, finished: true)
            == .highlighter(MarkGeometry.smoothed(points)))
        #expect(shape(.highlighter, from: a, to: b, points: points, shift: true) == .highlighter([a, b]))
    }

    @Test func toolsThatDoNotDragDrawNothing() {
        for tool: MarkTool in [.pointer, .text, .counter, .crop] {
            #expect(shape(tool, from: a, to: b) == nil)
        }
    }

    @Test func aTinyDragIsDroppedExceptStrokes() {
        #expect(!MarkDrag.keeps(tool: .rectangle, start: .zero, end: CGPoint(x: 1, y: 1)))
        #expect(MarkDrag.keeps(tool: .rectangle, start: .zero, end: CGPoint(x: 2, y: 0)))
        #expect(MarkDrag.keeps(tool: .pencil, start: a, end: a))
        #expect(MarkDrag.keeps(tool: .highlighter, start: a, end: a))
    }

    @Test func theSpotlightDimIsTheEditors() {
        #expect(MarkGeometry.spotlightDim == 0.55)
    }
}
