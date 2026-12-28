import CoreGraphics
import Testing
@testable import IslandCore

/// The live markup ring (Isaac 2026-12-21: the Apple Pencil "squeeze" menu as inspiration).
@Suite struct MarkupRingTests {
    func action(_ characters: String, unshifted: String = "", isEscape: Bool = false, command: Bool = false,
                control: Bool = false, option: Bool = false, shift: Bool = false, isRepeat: Bool = false,
                mode: LiveMarkupMode = .ring(returnsToDrawing: false)) -> LiveMarkupKey {
        MarkupRing.keyAction(characters: characters, unshifted: unshifted, isEscape: isEscape, command: command,
                             control: control, option: option, shift: shift, isRepeat: isRepeat, mode: mode)
    }

    @Test func theRingHoldsTheSpecsTwelveItems() {
        #expect(MarkupRing.items == [.tool(.pencil), .tool(.highlighter), .tool(.arrow), .tool(.rectangle),
                                     .tool(.ellipse), .tool(.spotlight), .color(0), .color(1), .color(2), .color(3),
                                     .keep, .clear])
        #expect(MarkupRing.colors == [MarkColor.palette[0], MarkColor.palette[2], MarkColor.palette[3],
                                      MarkColor.palette[4]])
        let titles = MarkupRing.items.map(\.title)
        #expect(titles == ["Pencil", "Highlighter", "Arrow", "Rectangle", "Ellipse", "Spotlight", "Red", "Yellow",
                           "Green", "Blue", "Keep", "Clear"])
        #expect(titles.allSatisfy { !$0.contains("\u{2014}") && !$0.contains("\u{2013}") })
    }

    @Test func ringKeysAreTheEditorsForItsToolsOnly() {
        for (key, tool) in zip(["p", "h", "a", "r", "o", "s"], MarkupRing.tools) {
            #expect(MarkupRing.item(forKey: Character(key)) == .tool(tool))
        }
        #expect(MarkupRing.item(forKey: "P") == .tool(.pencil))
        for (index, key) in ["1", "2", "3", "4"].enumerated() {
            #expect(MarkupRing.item(forKey: Character(key)) == .color(index))
        }
        #expect(MarkupRing.item(forKey: "k") == .keep)
        #expect(MarkupRing.item(forKey: "c") == .clear)
        for key in ["b", "t", "n", "x", "v", "f", "l", "5", "0"] {
            #expect(MarkupRing.item(forKey: Character(key)) == nil)
        }
        for item in MarkupRing.items { #expect(MarkupRing.item(forKey: item.key) == item) }
    }

    @Test func modifiedKeysPassThroughExceptUndo() {
        #expect(action("c", command: true) == .passThrough)
        #expect(action("q", command: true) == .passThrough)
        #expect(action("k", option: true) == .passThrough)
        #expect(action("c", control: true) == .passThrough)
        #expect(action("z", command: true) == .undo)
        #expect(action("z", command: true, mode: .drawing) == .undo)
        #expect(action("z", command: true, shift: true) == .passThrough)
        #expect(action("z", command: true, option: true) == .passThrough)
        #expect(action("\u{1B}", isEscape: true) == .escape)
        #expect(action("\u{1B}", isEscape: true, command: true) == .passThrough)
    }

    @Test func onlyASingleCharacterPicksAnItem() {
        #expect(action("cp") == .ignore)
        #expect(action("") == .ignore)
    }

    /// Isaac 2026-12-28: "can we add keyboard shortcuts for the markup tools?"
    @Test func theRingsKeysWorkWhileDrawingToo() {
        for mode in [LiveMarkupMode.ring(returnsToDrawing: false), .ring(returnsToDrawing: true), .drawing] {
            for item in MarkupRing.items { #expect(action(String(item.key), mode: mode) == .choose(item)) }
            #expect(action("R", shift: true, mode: mode) == .choose(.tool(.rectangle)))
            #expect(action("b", mode: mode) == .ignore)
            #expect(action("c", command: true, mode: mode) == .passThrough)
            #expect(action("k", option: true, mode: mode) == .passThrough)
            #expect(action("r", control: true, mode: mode) == .passThrough)
            #expect(action("\u{1B}", isEscape: true, mode: mode) == .escape)
        }
    }

    /// Shift is held to square or snap a shape, and turns a US keyboard's 1 into "!". A French one types 1 with Shift.
    @Test func shiftDoesNotHideAKey() {
        #expect(action("!", unshifted: "1", shift: true, mode: .drawing) == .choose(.color(0)))
        #expect(action("1", unshifted: "&", shift: true, mode: .drawing) == .choose(.color(0)))
        #expect(action("R", unshifted: "r", shift: true, mode: .drawing) == .choose(.tool(.rectangle)))
        #expect(action("!", unshifted: "1", command: true, shift: true, mode: .drawing) == .passThrough)
        #expect(action("?", unshifted: "/", shift: true, mode: .drawing) == .ignore)
    }

    @Test func noKeyIsTakenWhenNotDrawing() {
        for item in MarkupRing.items { #expect(action(String(item.key), mode: .idle) == .passThrough) }
        #expect(action("b", mode: .idle) == .passThrough)
        #expect(action("c", isRepeat: true, mode: .idle) == .passThrough)
        #expect(action("z", command: true, mode: .idle) == .passThrough)
        #expect(action("\u{1B}", isEscape: true, mode: .idle) == .passThrough)
    }

    @Test func aHeldKeyDoesNotRepeatAChoice() {
        for mode in [LiveMarkupMode.ring(returnsToDrawing: false), .drawing] {
            for item in MarkupRing.items { #expect(action(String(item.key), isRepeat: true, mode: mode) == .ignore) }
            #expect(action("c", command: true, isRepeat: true, mode: mode) == .passThrough)
            #expect(action("z", command: true, isRepeat: true, mode: mode) == .undo)
        }
    }

    @Test func everyButtonShowsItsKey() {
        #expect(MarkupRing.items.map(\.keyLabel) == ["P", "H", "A", "R", "O", "S", "1", "2", "3", "4", "K", "C"])
    }

    @Test func twelveButtonsFitWithTheirGaps() {
        #expect(MarkupRing.radius == 97)
        #expect(MarkupRing.extent == 119)
        for index in 0..<12 {
            let a = MarkupRing.offset(of: index), b = MarkupRing.offset(of: (index + 1) % 12)
            #expect(hypot(a.dx - b.dx, a.dy - b.dy) >= 50)
        }
    }

    @Test func theFirstButtonIsAtTheTopAndTheyRunClockwise() {
        let expected = [(0, CGVector(dx: 0, dy: 97)), (3, CGVector(dx: 97, dy: 0)), (6, CGVector(dx: 0, dy: -97)),
                        (9, CGVector(dx: -97, dy: 0))]
        for (index, vector) in expected {
            let offset = MarkupRing.offset(of: index)
            #expect(abs(offset.dx - vector.dx) < 1e-9 && abs(offset.dy - vector.dy) < 1e-9)
        }
    }

    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)

    @Test func theRingOpensAtThePointer() {
        let pointer = CGPoint(x: 700, y: 400)
        #expect(MarkupRing.center(pointer: pointer, visibleFrame: visible) == pointer)
    }

    @Test func theRingShiftsInwardNearAnEdge() {
        #expect(MarkupRing.center(pointer: CGPoint(x: 10, y: 870), visibleFrame: visible) == CGPoint(x: 119, y: 756))
        #expect(MarkupRing.center(pointer: CGPoint(x: 1435, y: 5), visibleFrame: visible) == CGPoint(x: 1321, y: 119))
    }

    @Test func theRingOpensAtTheNearestPointOfTheRecordedDisplay() {
        #expect(MarkupRing.center(pointer: CGPoint(x: -500, y: 400), visibleFrame: visible) == CGPoint(x: 119, y: 400))
        let second = CGRect(x: 2560, y: -200, width: 1920, height: 1055)
        #expect(MarkupRing.center(pointer: CGPoint(x: 100, y: 100), visibleFrame: second) == CGPoint(x: 2679, y: 100))
    }

    @Test func aFrameTooSmallCentresTheRing() {
        let narrow = CGRect(x: 0, y: 0, width: 200, height: 900)
        #expect(MarkupRing.center(pointer: CGPoint(x: 10, y: 10), visibleFrame: narrow) == CGPoint(x: 100, y: 119))
    }
}
