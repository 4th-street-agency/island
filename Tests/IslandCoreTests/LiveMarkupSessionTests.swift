import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Live markup's modes (Isaac 2026-12-21), never stuck in drawing.
@Suite struct LiveMarkupSessionTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    let rect = CGRect(x: 0, y: 0, width: 10, height: 10)

    func session() -> LiveMarkupSession { LiveMarkupSession(storedTool: "arrow", colorIndex: 0, keep: false) }

    func drawing() -> LiveMarkupSession {
        var session = session()
        session.shortcut()
        session.choose(.tool(.arrow), now: t0)
        return session
    }

    /// Drawing, with the ring reopened.
    func reopened() -> LiveMarkupSession {
        var session = drawing()
        session.shortcut()
        return session
    }

    @Test func itRemembersTheLastToolColourAndKeep() {
        let session = LiveMarkupSession(storedTool: "ellipse", colorIndex: 2, keep: true)
        #expect(session.tool == .ellipse)
        #expect(session.color == MarkupRing.colors[2])
        #expect(session.keep)
        #expect(session.mode == .idle)
        for stored in ["crop", "", "text"] {
            #expect(LiveMarkupSession(storedTool: stored, colorIndex: 0, keep: false).tool == .arrow)
        }
        for index in [7, -1] {
            #expect(LiveMarkupSession(storedTool: "arrow", colorIndex: index, keep: false).colorIndex == 0)
        }
    }

    @Test func theShortcutOpensAndClosesTheRing() {
        var session = session()
        session.shortcut()
        #expect(session.mode == .ring(returnsToDrawing: false))
        session.shortcut()
        #expect(session.mode == .idle)
    }

    @Test func escapeClosesTheRingWithoutChoosing() {
        var session = session()
        session.shortcut()
        session.escape()
        #expect(session.mode == .idle)
        #expect(session.tool == .arrow)
    }

    @Test func choosingAToolStartsDrawing() {
        var session = session()
        session.shortcut()
        session.choose(.tool(.rectangle), now: t0)
        #expect(session.mode == .drawing)
        #expect(session.tool == .rectangle)
    }

    @Test func coloursAndKeepLeaveTheRingOpen() {
        var session = session()
        session.shortcut()
        session.choose(.color(3), now: t0)
        #expect(session.mode == .ring(returnsToDrawing: false))
        #expect(session.colorIndex == 3)
        session.choose(.keep, now: t0)
        #expect(session.keep)
        #expect(session.mode == .ring(returnsToDrawing: false))
        session.choose(.keep, now: t0)
        #expect(!session.keep)
    }

    @Test func clearEmptiesTheMarksAndClosesTheRing() {
        var session = drawing()
        session.finishMark(.ellipse(rect), id: UUID(), now: t0)
        session.shortcut()
        session.choose(.clear, now: t0)
        #expect(session.mode == .drawing)
        #expect(session.marks.visible(at: t0).isEmpty)

        var idle = self.session()
        idle.shortcut()
        idle.choose(.clear, now: t0)
        #expect(idle.mode == .idle)
    }

    @Test func theShortcutWhileDrawingReopensTheRingWithoutEndingDrawing() {
        var session = reopened()
        #expect(session.mode == .ring(returnsToDrawing: true))
        #expect(session.mode.capturesPointer)
        session.shortcut()
        #expect(session.mode == .drawing)
        session.shortcut()
        session.closeRing()
        #expect(session.mode == .drawing)
    }

    @Test func escapeFromTheReopenedRingEndsDrawing() {
        var session = reopened()
        session.escape()
        #expect(session.mode == .idle)
    }

    @Test func escapeEndsDrawing() {
        var session = drawing()
        session.escape()
        #expect(session.mode == .idle)
        #expect(!session.mode.capturesPointer)
    }

    @Test func closingTheRingWhenItIsNotOpenDoesNothing() {
        var session = drawing()
        session.closeRing()
        #expect(session.mode == .drawing)
        var idle = self.session()
        idle.closeRing()
        #expect(idle.mode == .idle)
    }

    @Test func escapeIsHeldOnlyOutsideIdle() {
        #expect(!LiveMarkupMode.idle.holdsEscape)
        #expect(LiveMarkupMode.ring(returnsToDrawing: false).holdsEscape)
        #expect(LiveMarkupMode.ring(returnsToDrawing: true).holdsEscape)
        #expect(LiveMarkupMode.drawing.holdsEscape)
    }

    @Test func losingKeyEndsDrawing() {
        var session = drawing()
        session.marksLostKey()
        #expect(session.mode == .idle)
    }

    @Test func openingTheRingFromDrawingIsNotLosingFocus() {
        var session = reopened()
        session.marksLostKey()
        #expect(session.mode == .ring(returnsToDrawing: true))
    }

    @Test func theReopenedRingLosingKeyToTheMarksReturnsToDrawing() {
        var session = reopened()
        session.ringLostKey(toMarks: true)
        #expect(session.mode == .drawing)
    }

    @Test func theReopenedRingLosingKeyElsewhereEndsDrawing() {
        var session = reopened()
        session.ringLostKey(toMarks: false)
        #expect(session.mode == .idle)
        var fromIdle = self.session()
        fromIdle.shortcut()
        fromIdle.ringLostKey(toMarks: false)
        #expect(fromIdle.mode == .idle)
    }

    @Test func lateKeyLossDoesNothing() {
        var session = drawing()
        session.ringLostKey(toMarks: false)
        #expect(session.mode == .drawing)
        var idle = self.session()
        idle.marksLostKey()
        #expect(idle.mode == .idle)
    }

    @Test func aFinishedMarkUsesTheToolsColourAtMediumWidth() {
        var session = drawing()
        session.shortcut()
        session.choose(.color(1), now: t0)
        session.shortcut()
        let id = UUID()
        let added = session.finishMark(.ellipse(rect), id: id, now: t0)
        #expect(added)
        #expect(session.marks.visible(at: t0).map(\.mark)
            == [Mark(id: id, shape: .ellipse(rect), color: MarkupRing.colors[1], width: .medium)])
    }

    @Test func aMarkFinishedAfterDrawingEndedIsDropped() {
        var idle = session()
        let fromIdle = idle.finishMark(.ellipse(rect), id: UUID(), now: t0)
        #expect(!fromIdle)
        #expect(idle.marks.entries.isEmpty)
        var ring = reopened()
        let fromRing = ring.finishMark(.ellipse(rect), id: UUID(), now: t0)
        #expect(!fromRing)
        idle.add(Mark(shape: .ellipse(rect), color: .red, width: .medium), now: t0)
        #expect(idle.marks.entries.count == 1)
    }

    @Test func undoWorksFromTheRingAndWhileDrawing() {
        var session = drawing()
        session.finishMark(.ellipse(rect), id: UUID(), now: t0)
        session.finishMark(.ellipse(rect), id: UUID(), now: t0)
        session.shortcut()
        let fromRing = session.undo(now: t0)
        #expect(fromRing)
        #expect(session.marks.entries.count == 1)
        #expect(session.mode == .ring(returnsToDrawing: true))
        session.shortcut()
        let whileDrawing = session.undo(now: t0)
        #expect(whileDrawing)
        #expect(session.mode == .drawing)
    }

    @Test func choosingReportsRemovals() {
        var session = drawing()
        session.finishMark(.ellipse(rect), id: UUID(), now: t0)
        let coloured = session.choose(.color(1), now: t0 + 1)
        #expect(!coloured)
        let kept = session.choose(.keep, now: t0 + 3.61)
        #expect(kept)
        #expect(session.keep)
        session.add(Mark(shape: .ellipse(rect), color: .red, width: .medium), now: t0 + 4)
        let cleared = session.choose(.clear, now: t0 + 5)
        #expect(cleared)
        let nothing = session.choose(.clear, now: t0 + 5)
        #expect(!nothing)
    }

    @Test func aToolTheRingDoesNotHoldIsIgnored() {
        var session = session()
        session.shortcut()
        session.choose(.tool(.crop), now: t0)
        #expect(session.tool == .arrow)
        #expect(session.mode == .ring(returnsToDrawing: false))
    }

    @Test func removalsAreReported() {
        var session = drawing()
        session.finishMark(.ellipse(rect), id: UUID(), now: t0)
        let early = session.prune(at: t0 + 1)
        #expect(!early)
        let undone = session.undo(now: t0 + 10)
        #expect(!undone)
        let pruned = session.prune(at: t0 + 10)
        #expect(pruned)
        let empty = session.undo(now: t0 + 10)
        #expect(!empty)
    }
}
