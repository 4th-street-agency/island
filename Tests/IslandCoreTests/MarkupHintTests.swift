import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// The label a key's choice shows while drawing (Isaac 2026-12-28: "yes add a onscreen label").
@Suite struct MarkupHintTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    /// Green, drawing with the ring closed.
    func drawing() -> LiveMarkupSession {
        var session = LiveMarkupSession(storedTool: "arrow", colorIndex: 2, keep: false)
        session.shortcut()
        session.choose(.tool(.arrow), now: t0)
        return session
    }

    /// What picking `item` shows, from `session`.
    func hint(_ item: MarkupRingItem, from session: LiveMarkupSession) -> MarkupHint? {
        var after = session
        after.choose(item, now: t0)
        return MarkupHint(item, from: session.mode, in: after)
    }

    @Test func itNamesWhatWasPicked() {
        #expect(MarkupRing.items.map { hint($0, from: drawing())?.text }
            == ["Pencil", "Highlighter", "Arrow", "Rectangle", "Ellipse", "Spotlight", "Red", "Yellow", "Green", "Blue",
                "Keep on", "Cleared"])
        var kept = drawing()
        kept.choose(.keep, now: t0)
        #expect(hint(.keep, from: kept)?.text == "Keep off")
    }

    @Test func aToolWearsTheColourTheNextMarkGets() {
        let green = MarkupRing.colors[2]
        #expect(hint(.tool(.rectangle), from: drawing())?.icon == .symbol(MarkTool.rectangle.symbol, green))
        #expect(hint(.color(0), from: drawing())?.icon == .dot(MarkupRing.colors[0]))
        // A spotlight has no colour, and neither have Keep and Clear.
        #expect(hint(.tool(.spotlight), from: drawing())?.icon == .symbol(MarkTool.spotlight.symbol, nil))
        #expect(hint(.keep, from: drawing())?.icon == .symbol("pin.fill", nil))
        #expect(hint(.clear, from: drawing())?.icon == .symbol("trash", nil))
        var kept = drawing()
        kept.choose(.keep, now: t0)
        #expect(hint(.keep, from: kept)?.icon == .symbol("pin", nil))
    }

    @Test func theOpenRingNeedsNone() {
        var fromIdle = LiveMarkupSession(storedTool: "arrow", colorIndex: 0, keep: false)
        fromIdle.shortcut()
        var reopened = drawing()
        reopened.shortcut()
        for item in MarkupRing.items {
            #expect(hint(item, from: fromIdle) == nil)
            #expect(hint(item, from: reopened) == nil)
        }
    }

    @Test func noneWhenDrawingEndedMeanwhile() {
        let idle = LiveMarkupSession(storedTool: "arrow", colorIndex: 0, keep: false)
        #expect(MarkupHint(.color(0), from: .drawing, in: idle) == nil)
    }

    @Test func whatTheRingDoesNotHoldShowsNothing() {
        for item in [MarkupRingItem.tool(.crop), .color(4), .color(-1)] { #expect(hint(item, from: drawing()) == nil) }
    }

    @Test func itHoldsForASecondThenFadesUnlessMotionIsReduced() {
        #expect(MarkupHint.hold == 1)
        #expect(MarkupHint.fade(reduceMotion: false) == 0.25)
        #expect(MarkupHint.fade(reduceMotion: true) == 0)
    }

    let size = CGSize(width: 120, height: 32)
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)

    @Test func itSitsBelowAndRightOfThePointer() {
        let frame = MarkupHint.frame(size: size, pointer: CGPoint(x: 700, y: 400), in: visible)
        #expect(frame == CGRect(x: 716, y: 352, width: 120, height: 32))
    }

    /// Text and pointers come in fractions, which would blur the edge or cut it off.
    @Test func itSitsOnWholePoints() {
        let frame = MarkupHint.frame(size: CGSize(width: 82.6, height: 32), pointer: CGPoint(x: 700.3, y: 400.7),
                                     in: visible)
        #expect(frame == CGRect(x: 716, y: 353, width: 83, height: 32))
    }

    @Test func atAnEdgeItGoesToThePointersOtherSide() {
        let corner = MarkupHint.frame(size: size, pointer: CGPoint(x: 1430, y: 10), in: visible)
        #expect(corner == CGRect(x: 1294, y: 26, width: 120, height: 32))
    }

    @Test func itIsAlwaysInsideTheDisplayAndNeverUnderThePointer() {
        let second = CGRect(x: 2560, y: -200, width: 1920, height: 1055)
        for bounds in [visible, second] {
            for x in stride(from: bounds.minX, through: bounds.maxX, by: 20) {
                for y in stride(from: bounds.minY, through: bounds.maxY, by: 5) {
                    let pointer = CGPoint(x: x, y: y)
                    let frame = MarkupHint.frame(size: size, pointer: pointer, in: bounds)
                    #expect(bounds.contains(frame) && !frame.insetBy(dx: -8, dy: -8).contains(pointer))
                }
            }
        }
    }

    @Test func aPointerOnAnotherDisplayGetsTheNearestPlace() {
        let frame = MarkupHint.frame(size: size, pointer: CGPoint(x: -500, y: 2000), in: visible)
        #expect(frame == CGRect(x: 0, y: 843, width: 120, height: 32))
        let right = MarkupHint.frame(size: size, pointer: CGPoint(x: 3000, y: -300), in: visible)
        #expect(right == CGRect(x: 1320, y: 0, width: 120, height: 32))
    }
}
