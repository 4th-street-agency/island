import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

@Suite struct MarkModelTests {
    let size = CGSize(width: 1440, height: 900)

    func counter(at x: CGFloat) -> Mark {
        Mark(shape: .counter(center: CGPoint(x: x, y: 10), number: 0), color: .red, width: .medium)
    }

    @Test func stylesMatchTheSpec() {
        #expect(MarkWidth.allCases.map(\.stroke) == [2, 4, 7])
        #expect(MarkWidth.allCases.map(\.textSize) == [14, 18, 26])
        #expect(MarkWidth.allCases.map(\.counterDiameter) == [18, 24, 32])
        #expect(MarkColor.palette.count == 8)
        #expect(MarkColor.palette.first == .red)
        #expect(ArrowStyle.allCases == [.straight, .ringed, .curved, .double])
        #expect(TextStyle.allCases.map(\.title) == ["Plain", "Bold", "Outlined", "Pill", "Soft pill", "Shadow", "Mono"])
    }

    @Test func toolsRunInTheToolbarOrderWithTheirKeys() {
        #expect(MarkTool.toolbar == [.arrow, .rectangle, .filledRectangle, .ellipse, .line, .pencil, .highlighter, .text,
                                     .counter, .spotlight, .blur, .pixelate, .crop])
        #expect(MarkTool.toolbar.compactMap(\.key) == Array("arfolphtnsbxc"))
        #expect(MarkTool.forKey("v") == .pointer)
        #expect(MarkTool.forKey("A") == .arrow)
        #expect(MarkTool.forKey("z") == nil)
        #expect(!MarkTool.blur.usesColor && !MarkTool.spotlight.usesWidth && MarkTool.text.usesColor)
    }

    @Test func countersAreNumberedInOrderAndRenumberedOnDelete() {
        var document = MarkDocument(imageSize: size)
        let a = counter(at: 1), b = counter(at: 2), c = counter(at: 3)
        document.add(a)
        document.add(b)
        document.add(c)
        #expect(document.marks.map(\.counterNumber) == [1, 2, 3])
        document.remove(id: b.id)
        #expect(document.marks.map(\.counterNumber) == [1, 2])
        #expect(document.marks.map(\.id) == [a.id, c.id])
        document.add(counter(at: 4))
        #expect(document.marks.map(\.counterNumber) == [1, 2, 3])
    }

    @Test func replacingKeepsTheOrder() {
        var document = MarkDocument(imageSize: size)
        let box = Mark(shape: .rectangle(CGRect(x: 0, y: 0, width: 10, height: 10), filled: false), color: .red, width: .thin)
        let line = Mark(shape: .line(start: .zero, end: CGPoint(x: 5, y: 5)), color: .red, width: .thin)
        document.add(box)
        document.add(line)
        var blue = box
        blue.color = MarkColor.palette[4]
        document.replace(blue)
        #expect(document.marks.map(\.id) == [box.id, line.id])
        #expect(document.mark(id: box.id)?.color == MarkColor.palette[4])
    }

    @Test func cropsBelowEightPointsAreNotApplied() {
        var document = MarkDocument(imageSize: size)
        #expect(document.renderedSize == size)
        // Mutating calls stay outside #expect, which evaluates its expression on a copy.
        let tooSmall = document.setCrop(CGRect(x: 10, y: 10, width: 7, height: 300))
        #expect(!tooSmall)
        #expect(document.crop == nil)
        let applied = document.setCrop(CGRect(x: 10, y: 10, width: 400, height: 300))
        #expect(applied)
        #expect(document.renderedSize == CGSize(width: 400, height: 300))
        #expect(document.canvasRect == CGRect(x: 10, y: 10, width: 400, height: 300))
        // A crop past the edge is clamped to the image.
        let clamped = document.setCrop(CGRect(x: 1400, y: 800, width: 400, height: 300))
        #expect(clamped)
        #expect(document.crop == CGRect(x: 1400, y: 800, width: 40, height: 100))
        let removed = document.setCrop(nil)
        #expect(removed)
        #expect(document.renderedSize == size)
    }

    @Test func undoingACropLeavesMarksInPlace() {
        var history = MarkHistory(MarkDocument(imageSize: size))
        var document = history.current
        _ = document.setCrop(CGRect(x: 100, y: 100, width: 500, height: 400))
        history.commit(document)
        let box = Mark(shape: .rectangle(CGRect(x: 200, y: 200, width: 50, height: 50), filled: false), color: .red, width: .medium)
        document.add(box)
        history.commit(document)
        history.undo()
        history.undo()
        #expect(history.current.crop == nil)
        history.redo()
        history.redo()
        #expect(history.current.mark(id: box.id)?.shape == .rectangle(CGRect(x: 200, y: 200, width: 50, height: 50), filled: false))
    }

    @Test func spotlightsBlursAndPixelatesDrawBeforeTheRest() {
        var document = MarkDocument(imageSize: size)
        let arrow = Mark(shape: .arrow(start: .zero, end: CGPoint(x: 9, y: 9), bend: nil, style: .straight), color: .red, width: .medium)
        let spot = Mark(shape: .spotlight(CGRect(x: 0, y: 0, width: 20, height: 20)), color: .red, width: .medium)
        let blur = Mark(shape: .blur(CGRect(x: 0, y: 0, width: 20, height: 20)), color: .red, width: .medium)
        document.add(arrow)
        document.add(spot)
        document.add(blur)
        #expect(document.drawOrder.map(\.id) == [spot.id, blur.id, arrow.id])
    }
}
