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

    /// Each tool's colour, width and styles carry over to the next editor (Isaac 2026-10-07).
    @Test func toolStylesSurviveBeingStored() {
        let custom = MarkColor(0.12, 0.5, 0.25, 0.9)
        let styles: [MarkTool: MarkToolStyle] = [
            .rectangle: MarkToolStyle(color: custom, width: .thick),
            .arrow: MarkToolStyle(color: .palette[4], width: .thin, arrow: .curved),
            .text: MarkToolStyle(text: .outlined),
        ]
        let stored = MarkToolStyle.store(styles)
        #expect(MarkToolStyle.restore(stored) == styles)
        #expect(MarkToolStyle.restore("") == [:])
        #expect(MarkToolStyle.restore("not json") == [:])
        // The defaults: red, medium, straight arrows, pill texts.
        #expect(MarkToolStyle() == MarkToolStyle(color: .red, width: .medium, arrow: .straight, text: .pill))
        #expect(SettingsPage.placement(of: .annotateStyles) == .stored(.capture))
    }

    /// The editor opens on the last tool picked (Isaac 2026-10-07), never on Crop.
    @Test func theLastPickedToolIsRemembered() {
        #expect(MarkTool.remembered("rectangle") == .rectangle)
        #expect(MarkTool.remembered("pointer") == .pointer)
        #expect(MarkTool.remembered("crop") == .arrow)
        #expect(MarkTool.remembered("") == .arrow)
        #expect(MarkTool.remembered("lasso") == .arrow)
        #expect(!MarkTool.crop.isRemembered && MarkTool.blur.isRemembered)
        #expect(SettingsPage.placement(of: .annotateLastTool) == .stored(.capture))
    }

    @Test func toolsRunInTheToolbarOrderWithTheirKeys() {
        // Select leads the toolbar (Isaac 2026-10-07: a mark could not be found again to move it).
        #expect(MarkTool.toolbar == [.pointer, .arrow, .rectangle, .filledRectangle, .ellipse, .line, .pencil,
                                     .highlighter, .text, .counter, .spotlight, .blur, .pixelate, .crop])
        #expect(MarkTool.toolbar.compactMap(\.key) == Array("varfolphtnsbxc"))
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

@Suite struct MarkGeometryTests {
    let none: TextBounds = { _ in .zero }

    func box(_ rect: CGRect, filled: Bool = false) -> Mark {
        Mark(shape: .rectangle(rect, filled: filled), color: .red, width: .medium)
    }

    @Test func strokedShapesAreHitNearTheirStrokeOnly() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let outline = box(CGRect(x: 100, y: 100, width: 200, height: 100))
        document.add(outline)
        #expect(MarkGeometry.hitTest(CGPoint(x: 105, y: 150), in: document, textBounds: none, reach: .outline) == outline.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 150), in: document, textBounds: none, reach: .outline) == nil)
        // Outside the stroke's reach: 6 pt of tolerance plus half the 4 pt stroke.
        #expect(MarkGeometry.hitTest(CGPoint(x: 91, y: 150), in: document, textBounds: none, reach: .outline) == nil)
    }

    /// The Select tool grabs a box or an ellipse anywhere inside it (Isaac 2026-10-07, A).
    @Test func theSelectToolGrabsInsideShapes() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let outline = box(CGRect(x: 100, y: 100, width: 200, height: 100))
        let oval = Mark(shape: .ellipse(CGRect(x: 300, y: 300, width: 100, height: 60)), color: .red, width: .medium)
        document.add(outline)
        document.add(oval)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 150), in: document, textBounds: none, reach: .area) == outline.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 350, y: 330), in: document, textBounds: none, reach: .area) == oval.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 350, y: 330), in: document, textBounds: none, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 91, y: 150), in: document, textBounds: none, reach: .area) == nil)
    }

    /// With a drawing tool, a spotlight, blur or pixelate box is grabbed by its edge, so marks can be drawn inside it.
    @Test func drawingToolsGrabAreaMarksByTheirEdge() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let blur = Mark(shape: .blur(CGRect(x: 100, y: 100, width: 200, height: 200)), color: .red, width: .medium)
        document.add(blur)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 200), in: document, textBounds: none, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 103, y: 200), in: document, textBounds: none, reach: .outline) == blur.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 200), in: document, textBounds: none, reach: .area) == blur.id)
    }

    /// The 6 pt reach is in view points (stress test): at fit scale on an 8K capture a thin line is about 2 view points
    /// wide, so the reach in image points grows as the view shrinks the image, and narrows when zoomed in.
    @Test func theReachIsSixViewPointsWhateverTheZoom() {
        var document = MarkDocument(imageSize: CGSize(width: 7680, height: 4320))
        let line = Mark(shape: .line(start: CGPoint(x: 0, y: 1000), end: CGPoint(x: 4000, y: 1000)), color: .red, width: .thin)
        document.add(line)
        // A quarter size: 6 view points are 24 image points, plus half the 2 pt stroke.
        let near = CGPoint(x: 2000, y: 1020)
        #expect(MarkGeometry.hitTest(near, in: document, textBounds: none, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(near, in: document, textBounds: none, reach: .outline, viewScale: 0.25) == line.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 2000, y: 1026), in: document, textBounds: none, reach: .outline,
                                     viewScale: 0.25) == nil)
        // 400%: 6 view points are 1.5 image points, so a press 4 image points off misses.
        let close = CGPoint(x: 2000, y: 1004)
        #expect(MarkGeometry.hitTest(close, in: document, textBounds: none, reach: .outline) == line.id)
        #expect(MarkGeometry.hitTest(close, in: document, textBounds: none, reach: .outline, viewScale: 4) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 2000, y: 1002), in: document, textBounds: none, reach: .outline,
                                     viewScale: 4) == line.id)
    }

    @Test func edgesTextsAndCountersScaleTheirReachToo() {
        var document = MarkDocument(imageSize: CGSize(width: 2000, height: 2000))
        let blur = Mark(shape: .blur(CGRect(x: 100, y: 100, width: 400, height: 400)), color: .red, width: .medium)
        let counter = Mark(shape: .counter(center: CGPoint(x: 1500, y: 1500), number: 1), color: .red, width: .medium)
        let text = Mark(shape: .text(origin: CGPoint(x: 1000, y: 100), string: "Hi", style: .plain), color: .red,
                        width: .medium)
        document.add(blur)
        document.add(counter)
        document.add(text)
        let bounds: TextBounds = { _ in CGRect(x: 1000, y: 100, width: 40, height: 22) }
        // A blur's edge band: 6 image points at 100%, 12 at 50%.
        #expect(MarkGeometry.hitTest(CGPoint(x: 110, y: 300), in: document, textBounds: bounds, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 110, y: 300), in: document, textBounds: bounds, reach: .outline,
                                     viewScale: 0.5) == blur.id)
        // A counter: 12 pt radius plus the reach.
        #expect(MarkGeometry.hitTest(CGPoint(x: 1520, y: 1500), in: document, textBounds: bounds, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 1520, y: 1500), in: document, textBounds: bounds, reach: .outline,
                                     viewScale: 0.5) == counter.id)
        // A text: its bounds plus the reach.
        #expect(MarkGeometry.hitTest(CGPoint(x: 1050, y: 90), in: document, textBounds: bounds, reach: .outline) == nil)
        #expect(MarkGeometry.hitTest(CGPoint(x: 1050, y: 90), in: document, textBounds: bounds, reach: .outline,
                                     viewScale: 0.5) == text.id)
    }

    /// A drag redraws only the live mark's area: its bounds and room for an arrow head, a ring or a counter's number.
    @Test func aDragRedrawsAroundTheLiveMarkOnly() {
        let arrow = Mark(shape: .arrow(start: CGPoint(x: 100, y: 100), end: CGPoint(x: 300, y: 100), bend: nil,
                                       style: .ringed), color: .red, width: .thick)
        let area = MarkGeometry.redrawBounds(of: arrow, textBounds: none)
        // The head is 4 x 7 + 6 = 34 long and spreads 28 degrees; the ring is 13.5 round the start.
        #expect(area.contains(CGRect(x: 100 - 14, y: 100 - 17, width: 200 + 14, height: 34)))
        #expect(area.width < 300)
        #expect(MarkGeometry.redrawsEverything(arrow) == false)
        // A spotlight dims everything outside it, so the whole image changes.
        let spot = Mark(shape: .spotlight(CGRect(x: 10, y: 10, width: 50, height: 50)), color: .red, width: .medium)
        #expect(MarkGeometry.redrawsEverything(spot))
    }

    @Test func eachToolPressesWithItsReach() {
        #expect(MarkHitReach.forTool(.pointer) == .area)
        #expect(MarkHitReach.forTool(.rectangle) == .outline)
        #expect(MarkHitReach.forTool(.blur) == .outline)
        #expect(MarkGeometry.handleReach == 9)
    }

    @Test func filledShapesAreHitAnywhereInside() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let fill = box(CGRect(x: 100, y: 100, width: 200, height: 100), filled: true)
        document.add(fill)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 150), in: document, textBounds: none, reach: .outline) == fill.id)
    }

    @Test func theTopmostMarkWins() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let below = box(CGRect(x: 100, y: 100, width: 200, height: 100), filled: true)
        let above = Mark(shape: .line(start: CGPoint(x: 0, y: 150), end: CGPoint(x: 400, y: 150)), color: .red, width: .medium)
        document.add(below)
        document.add(above)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 152), in: document, textBounds: none, reach: .area) == above.id)
        // A blur draws under every other mark, so it is never above them.
        let blur = Mark(shape: .blur(CGRect(x: 0, y: 0, width: 500, height: 500)), color: .red, width: .medium)
        document.add(blur)
        #expect(MarkGeometry.hitTest(CGPoint(x: 200, y: 152), in: document, textBounds: none, reach: .area) == above.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 450, y: 450), in: document, textBounds: none, reach: .area) == blur.id)
    }

    @Test func textAndCountersAreHitOnTheirArea() {
        var document = MarkDocument(imageSize: CGSize(width: 500, height: 500))
        let text = Mark(shape: .text(origin: CGPoint(x: 10, y: 10), string: "Hi", style: .plain), color: .red, width: .medium)
        let counter = Mark(shape: .counter(center: CGPoint(x: 300, y: 300), number: 1), color: .red, width: .medium)
        document.add(text)
        document.add(counter)
        let bounds: TextBounds = { _ in CGRect(x: 10, y: 10, width: 40, height: 22) }
        #expect(MarkGeometry.hitTest(CGPoint(x: 30, y: 20), in: document, textBounds: bounds, reach: .outline) == text.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 310, y: 300), in: document, textBounds: bounds, reach: .outline) == counter.id)
        #expect(MarkGeometry.hitTest(CGPoint(x: 330, y: 300), in: document, textBounds: bounds, reach: .outline) == nil)
    }

    @Test func handlesDependOnTheKind() {
        #expect(MarkGeometry.handles(of: box(CGRect(x: 0, y: 0, width: 10, height: 10))).count == 8)
        let curved = Mark(shape: .arrow(start: .zero, end: CGPoint(x: 10, y: 0), bend: CGPoint(x: 5, y: 2), style: .curved),
                          color: .red, width: .medium)
        #expect(MarkGeometry.handles(of: curved) == [.start, .end, .bend])
        let straight = Mark(shape: .line(start: .zero, end: CGPoint(x: 10, y: 0)), color: .red, width: .medium)
        #expect(MarkGeometry.handles(of: straight) == [.start, .end])
        let pencil = Mark(shape: .pencil([.zero, CGPoint(x: 3, y: 3)]), color: .red, width: .medium)
        #expect(MarkGeometry.handles(of: pencil).isEmpty)
    }

    @Test func draggingABoxHandleMovesItsEdges() {
        let mark = box(CGRect(x: 100, y: 100, width: 200, height: 100))
        #expect(MarkGeometry.position(of: .box(4), in: mark) == CGPoint(x: 300, y: 200))
        let wider = MarkGeometry.reshaped(mark, handle: .box(3), to: CGPoint(x: 350, y: 999), square: false)
        #expect(wider.shape == .rectangle(CGRect(x: 100, y: 100, width: 250, height: 100), filled: false))
        // Past the opposite edge it flips rather than going negative.
        let flipped = MarkGeometry.reshaped(mark, handle: .box(0), to: CGPoint(x: 400, y: 50), square: false)
        #expect(flipped.shape == .rectangle(CGRect(x: 300, y: 50, width: 100, height: 150), filled: false))
        let square = MarkGeometry.reshaped(mark, handle: .box(4), to: CGPoint(x: 400, y: 250), square: true)
        #expect(square.shape == .rectangle(CGRect(x: 100, y: 100, width: 300, height: 300), filled: false))
    }

    @Test func draggingAnEndOrTheBendReshapesAnArrow() {
        let arrow = Mark(shape: .arrow(start: .zero, end: CGPoint(x: 100, y: 0), bend: CGPoint(x: 50, y: 20), style: .curved),
                         color: .red, width: .medium)
        let moved = MarkGeometry.reshaped(arrow, handle: .end, to: CGPoint(x: 120, y: 10), square: false)
        #expect(moved.shape == .arrow(start: .zero, end: CGPoint(x: 120, y: 10), bend: CGPoint(x: 50, y: 20), style: .curved))
        let bent = MarkGeometry.reshaped(arrow, handle: .bend, to: CGPoint(x: 50, y: 60), square: false)
        #expect(bent.shape == .arrow(start: .zero, end: CGPoint(x: 100, y: 0), bend: CGPoint(x: 50, y: 60), style: .curved))
    }

    @Test func movingShiftsEveryPoint() {
        let pencil = Mark(shape: .pencil([CGPoint(x: 1, y: 1), CGPoint(x: 2, y: 3)]), color: .red, width: .medium)
        #expect(MarkGeometry.moved(pencil, by: CGVector(dx: 10, dy: -1)).shape
                == .pencil([CGPoint(x: 11, y: 0), CGPoint(x: 12, y: 2)]))
        let counter = Mark(shape: .counter(center: CGPoint(x: 5, y: 5), number: 3), color: .red, width: .medium)
        #expect(MarkGeometry.moved(counter, by: CGVector(dx: 1, dy: 1)).shape == .counter(center: CGPoint(x: 6, y: 6), number: 3))
    }

    @Test func boundsCoverTheStroke() {
        let line = Mark(shape: .line(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 110, y: 10)), color: .red, width: .medium)
        #expect(MarkGeometry.bounds(of: line, textBounds: none) == CGRect(x: 8, y: 8, width: 104, height: 4))
        let counter = Mark(shape: .counter(center: CGPoint(x: 50, y: 50), number: 1), color: .red, width: .thick)
        #expect(MarkGeometry.bounds(of: counter, textBounds: none) == CGRect(x: 34, y: 34, width: 32, height: 32))
    }
}

@Suite struct MarkDrawingTests {
    @Test func shiftSnapsLinesTo45DegreeSteps() {
        // The distance is kept, so the snapped point is hypot(CGFloat(100), 10) along the axis.
        #expect(MarkGeometry.snapped45(from: .zero, to: CGPoint(x: 100, y: 10)) == CGPoint(x: hypot(CGFloat(100), 10), y: 0))
        let diagonal = MarkGeometry.snapped45(from: .zero, to: CGPoint(x: 100, y: 90))
        #expect(abs(diagonal.x - diagonal.y) < 0.001)
        #expect(abs(hypot(diagonal.x, diagonal.y) - hypot(100, 90)) < 0.001)
        #expect(MarkGeometry.snapped45(from: .zero, to: CGPoint(x: -3, y: 80)) == CGPoint(x: 0, y: hypot(CGFloat(3), 80)))
    }

    @Test func shiftMakesBoxesSquare() {
        #expect(MarkGeometry.squared(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 110, y: 50)) == CGPoint(x: 110, y: 110))
        #expect(MarkGeometry.squared(from: CGPoint(x: 10, y: 10), to: CGPoint(x: -30, y: 0)) == CGPoint(x: -30, y: -30))
    }

    @Test func aCurvedArrowStartsBent20PercentOffTheLine() {
        let bend = MarkGeometry.defaultBend(start: .zero, end: CGPoint(x: 100, y: 0))
        #expect(abs(bend.x - 50) < 0.001)
        #expect(abs(abs(bend.y) - 20) < 0.001)
    }

    @Test func pencilPointsAreThinnedThenSmoothed() {
        let raw = [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10.5, y: 0), CGPoint(x: 10, y: 10)]
        let thin = MarkGeometry.thinned(raw)
        #expect(thin == [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0), CGPoint(x: 10, y: 10)])
        let smooth = MarkGeometry.chaikin(thin, passes: 1)
        // Chaikin keeps the ends and cuts each corner at 1/4 and 3/4.
        #expect(smooth.first == CGPoint(x: 0, y: 0))
        #expect(smooth.last == CGPoint(x: 10, y: 10))
        // Each of the 2 segments gives its 1/4 and 3/4 points, plus the two ends: 2n points for n.
        #expect(smooth.count == 6)
        #expect(MarkGeometry.smoothed(raw).count == 12)
        #expect(MarkGeometry.smoothed([CGPoint(x: 3, y: 3)]) == [CGPoint(x: 3, y: 3)])
    }

    @Test func pixelateBlocksGrowWithTheBox() {
        #expect(MarkGeometry.pixelateBlock(for: CGRect(x: 0, y: 0, width: 60, height: 40)) == 10)
        #expect(MarkGeometry.pixelateBlock(for: CGRect(x: 0, y: 0, width: 600, height: 240)) == 20)
    }

    @Test func aCropStaysOnTheImageAndCanKeepItsRatio() {
        let size = CGSize(width: 1000, height: 600)
        #expect(MarkGeometry.cropRect(from: CGPoint(x: 900, y: 500), to: CGPoint(x: 1200, y: 700), imageSize: size, aspect: nil)
                == CGRect(x: 900, y: 500, width: 100, height: 100))
        let locked = MarkGeometry.cropRect(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 500, y: 200), imageSize: size, aspect: 2)
        #expect(locked == CGRect(x: 100, y: 100, width: 400, height: 200))
    }
}

@Suite struct MarkKeyTests {
    func state(text: Bool = false, crop: Bool = false, selection: Bool = false, tool: MarkTool = .arrow) -> MarkKeyState {
        MarkKeyState(editingText: text, cropping: crop, hasSelection: selection, tool: tool)
    }

    @Test func whileTypingEveryKeyGoesToTheText() {
        for character in "artvx" {
            #expect(MarkKeys.action(for: .character(character), state: state(text: true)) == .typeIntoText)
        }
        #expect(MarkKeys.action(for: .delete, state: state(text: true, selection: true)) == .typeIntoText)
        #expect(MarkKeys.action(for: .escape, state: state(text: true)) == .endTextEditing)
        #expect(MarkKeys.action(for: .returnKey, state: state(text: true)) == .endTextEditing)
    }

    @Test func whileCroppingReturnAppliesAndEscapeCancels() {
        #expect(MarkKeys.action(for: .returnKey, state: state(crop: true, tool: .crop)) == .applyCrop)
        #expect(MarkKeys.action(for: .escape, state: state(crop: true, tool: .crop)) == .cancelCrop)
    }

    @Test func escapeStepsBackOneLevelAtATime() {
        #expect(MarkKeys.action(for: .escape, state: state(selection: true)) == .clearSelection)
        #expect(MarkKeys.action(for: .escape, state: state(tool: .arrow)) == .pointerTool)
        #expect(MarkKeys.action(for: .escape, state: state(tool: .pointer)) == .close)
    }

    @Test func otherwiseLettersChooseToolsAndReturnIsDone() {
        #expect(MarkKeys.action(for: .character("r"), state: state()) == .chooseTool(.rectangle))
        #expect(MarkKeys.action(for: .character("V"), state: state()) == .chooseTool(.pointer))
        #expect(MarkKeys.action(for: .character("z"), state: state()) == MarkKeyAction.none)
        #expect(MarkKeys.action(for: .returnKey, state: state()) == .done)
        #expect(MarkKeys.action(for: .delete, state: state(selection: true)) == .deleteSelection)
        #expect(MarkKeys.action(for: .delete, state: state()) == MarkKeyAction.none)
        #expect(MarkKeys.action(for: .arrow(dx: 1, dy: 0, shift: true), state: state(selection: true)) == .nudge(dx: 10, dy: 0))
        #expect(MarkKeys.action(for: .arrow(dx: 0, dy: -1, shift: false), state: state()) == MarkKeyAction.none)
    }
}

@Suite struct MarkHistoryTests {
    @Test func undoAndRedoWalkTheSteps() {
        var history = MarkHistory(0)
        #expect(!history.canUndo)
        history.commit(1)
        history.commit(2)
        let undone = history.undo()
        #expect(undone)
        #expect(history.current == 1)
        let redone = history.redo()
        #expect(redone)
        #expect(history.current == 2)
        let nothingToRedo = history.redo()
        #expect(!nothingToRedo)
        // Committing the same state is no step.
        history.commit(2)
        history.undo()
        #expect(history.current == 1)
        history.commit(5)
        #expect(!history.canRedo)
    }

    @Test func itKeepsTwoHundredSteps() {
        var history = MarkHistory(0)
        for value in 1...250 { history.commit(value) }
        var steps = 0
        while history.undo() { steps += 1 }
        #expect(steps == 200)
        #expect(history.current == 50)
    }

    @Test func undoingACounterDeletionRestoresTheNumbers() {
        var document = MarkDocument(imageSize: CGSize(width: 100, height: 100))
        let marks = (1...3).map { Mark(shape: .counter(center: CGPoint(x: CGFloat($0), y: 0), number: 0), color: .red, width: .medium) }
        for mark in marks { document.add(mark) }
        var history = MarkHistory(document)
        document.remove(id: marks[0].id)
        history.commit(document)
        #expect(history.current.marks.map(\.counterNumber) == [1, 2])
        history.undo()
        #expect(history.current.marks.map(\.counterNumber) == [1, 2, 3])
        #expect(history.current.marks.map(\.id) == marks.map(\.id))
    }
}

/// Final review fixes (2026-10-05).
@Suite struct AnnotateReviewFixTests {
    /// I-1: a blur dragged past the image edge only covers, and only uses, the part on the image.
    @Test func effectBoxesAreClampedToTheImage() {
        let size = CGSize(width: 600, height: 400)
        #expect(MarkGeometry.effectRect(CGRect(x: 550, y: 350, width: 100, height: 100), imageSize: size)
                == CGRect(x: 550, y: 350, width: 50, height: 50))
        #expect(MarkGeometry.effectRect(CGRect(x: 10, y: 10, width: 50, height: 50), imageSize: size)
                == CGRect(x: 10, y: 10, width: 50, height: 50))
        #expect(MarkGeometry.effectRect(CGRect(x: 700, y: 10, width: 50, height: 50), imageSize: size) == nil)
    }

    /// I-3: Done never overwrites a file Island does not own (a macOS screenshot the tray only points at) or a
    /// non-PNG; it saves a new tray copy instead. Nothing changed means nothing is written.
    @Test func doneOverwritesOnlyIslandsOwnPNGs() {
        let own = TrayItem(kind: .image, name: "Island Capture 2026-10-05 at 14.03.22.png", storedPath: "a/b.png", addedAt: Date())
        #expect(AnnotateSave.target(for: own, hasChanges: true) == .overwrite)
        #expect(AnnotateSave.target(for: own, hasChanges: false) == .skip)
        let screenshot = TrayItem(kind: .image, name: "Screenshot 2026-10-05 at 14.03.22.png",
                                  referencePath: "/Users/x/Desktop/Screenshot 2026-10-05 at 14.03.22.png", addedAt: Date())
        #expect(AnnotateSave.target(for: screenshot, hasChanges: true) == .newCopy(name: "Screenshot 2026-10-05 at 14.03.22 edited.png"))
        let jpeg = TrayItem(kind: .image, name: "Photo.jpg", storedPath: "c/Photo.jpg", addedAt: Date())
        #expect(AnnotateSave.target(for: jpeg, hasChanges: true) == .newCopy(name: "Photo edited.png"))
    }

    /// Pressing on any mark selects and moves it whatever the tool (Isaac 2026-10-07); elsewhere the tool draws.
    @Test func pressingAMarkMovesItWithAnyTool() {
        let id = UUID(), other = UUID()
        #expect(MarkPress.action(tool: .rectangle, selection: id, hit: id, clickCount: 1) == .move(id))
        #expect(MarkPress.action(tool: .rectangle, selection: id, hit: other, clickCount: 1) == .move(other))
        #expect(MarkPress.action(tool: .arrow, selection: nil, hit: other, clickCount: 1) == .move(other))
        // Crop always crops, over marks too.
        #expect(MarkPress.action(tool: .crop, selection: nil, hit: other, clickCount: 1) == .draw)
        #expect(MarkPress.action(tool: .rectangle, selection: id, hit: nil, clickCount: 1) == .draw)
        #expect(MarkPress.action(tool: .pointer, selection: nil, hit: other, clickCount: 1) == .move(other))
        #expect(MarkPress.action(tool: .pointer, selection: id, hit: nil, clickCount: 1) == .deselect)
        #expect(MarkPress.action(tool: .arrow, selection: nil, hit: other, clickCount: 2) == .editOrMove(other))
    }
}

/// The text field grows a line for each Shift Return (stress test: it stayed one line high).
@Suite struct MarkTextTests {
    @Test func everyNewLineAddsALineEvenAtTheEnd() {
        #expect(MarkText.lineCount("") == 1)
        #expect(MarkText.lineCount("Hello") == 1)
        #expect(MarkText.lineCount("Hello\n") == 2)
        #expect(MarkText.lineCount("Hello\nthere") == 2)
        #expect(MarkText.lineCount("a\r\nb\nc") == 3)
    }
}
