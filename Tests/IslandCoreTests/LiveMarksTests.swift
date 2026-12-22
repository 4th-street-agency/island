import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

/// Live markup's fading marks (Isaac 2026-12-21: "fading marks").
@Suite struct LiveMarksTests {
    let t0 = Date(timeIntervalSinceReferenceDate: 1_000)

    func box(_ x: CGFloat = 0) -> Mark {
        Mark(shape: .rectangle(CGRect(x: x, y: 0, width: 10, height: 10), filled: false), color: .red, width: .medium)
    }

    func spotlight(_ x: CGFloat) -> Mark {
        Mark(shape: .spotlight(CGRect(x: x, y: 0, width: 10, height: 10)), color: .red, width: .medium)
    }

    func opacity(_ marks: LiveMarks, at seconds: TimeInterval) -> Double? {
        marks.visible(at: t0 + seconds).first?.opacity
    }

    func isClose(_ value: Double?, to expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-9 } ?? false
    }

    @Test func aMarkHoldsThreeSecondsThenFadesOverPointSix() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        for seconds in [0, 2.99, 3] { #expect(isClose(opacity(marks, at: seconds), to: 1)) }
        #expect(isClose(opacity(marks, at: 3.3), to: 0.5))
        #expect(marks.visible(at: t0 + 3.6).isEmpty)
        #expect(marks.visible(at: t0 + 10).isEmpty)
    }

    @Test func theMarkBeingDrawnIsAlwaysFull() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        let drawing = box(20)
        #expect(marks.visible(at: t0 + 100, drawing: drawing).last == LiveMarks.Visible(mark: drawing, opacity: 1))
    }

    @Test func keptMarksStayFull() {
        var marks = LiveMarks(keep: true)
        marks.add(box(), finishedAt: t0)
        #expect(isClose(opacity(marks, at: 100), to: 1))
        #expect(!marks.isFading(at: t0 + 3.3))
        #expect(marks.nextFadeStart(after: t0) == nil)
    }

    @Test func turningKeepOffStartsEveryHoldAgain() {
        var marks = LiveMarks(keep: true)
        marks.add(box(), finishedAt: t0)
        let removed = marks.setKeep(false, now: t0 + 50)
        #expect(!removed)
        #expect(isClose(opacity(marks, at: 52), to: 1))
        #expect(isClose(opacity(marks, at: 53.3), to: 0.5))
    }

    @Test func turningKeepOnHoldsFadingMarks() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        let removed = marks.setKeep(true, now: t0 + 3.3)
        #expect(!removed)
        #expect(isClose(opacity(marks, at: 3.3), to: 1))
        #expect(isClose(opacity(marks, at: 60), to: 1))
    }

    /// Its last frame was at almost nothing: gone silently, that frame stayed on screen and in the video.
    @Test func turningKeepOnSaysWhenItRemovedAMark() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        marks.add(box(20), finishedAt: t0 + 1)
        let removed = marks.setKeep(true, now: t0 + 3.61)
        #expect(removed)
        #expect(marks.entries.count == 1)
        let again = marks.setKeep(true, now: t0 + 60)
        #expect(!again)
    }

    @Test func turningKeepOffWhenItIsOffChangesNothing() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        let before = marks
        let removed = marks.setKeep(false, now: t0 + 10)
        #expect(!removed)
        #expect(marks == before)
        #expect(marks.visible(at: t0 + 10).isEmpty)
    }

    @Test func undoRemovesTheNewestVisibleMarkOnly() {
        var marks = LiveMarks()
        let a = box(), b = box(20)
        marks.add(a, finishedAt: t0)
        marks.add(b, finishedAt: t0 + 1)
        let undone = marks.undo(at: t0 + 2)
        #expect(undone)
        #expect(marks.entries.map(\.mark) == [a])

        var faded = LiveMarks()
        faded.add(a, finishedAt: t0)
        faded.add(b, finishedAt: t0)
        let before = faded.entries
        let nothing = faded.undo(at: t0 + 5)
        #expect(!nothing)
        #expect(faded.entries == before)
    }

    @Test func clearRemovesEverything() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        marks.add(box(20), finishedAt: t0)
        let first = marks.clear()
        #expect(first)
        #expect(marks.visible(at: t0).isEmpty)
        let second = marks.clear()
        #expect(!second)
    }

    @Test func pruneSaysWhenItRemovedAMark() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        let early = marks.prune(at: t0 + 3.59)
        #expect(!early)
        #expect(marks.entries.count == 1)
        let due = marks.prune(at: t0 + 3.6)
        #expect(due)
        #expect(marks.entries.isEmpty)
        let again = marks.prune(at: t0 + 4)
        #expect(!again)
    }

    @Test func fadingIsOnlyThePointSixSeconds() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        #expect(!marks.isFading(at: t0 + 2.9))
        #expect(marks.isFading(at: t0 + 3))
        #expect(marks.isFading(at: t0 + 3.5))
        #expect(!marks.isFading(at: t0 + 3.6))
    }

    @Test func theNextFadeStartIsTheEarliestHoldEnd() {
        var marks = LiveMarks()
        marks.add(box(), finishedAt: t0)
        marks.add(box(20), finishedAt: t0 + 1)
        #expect(marks.nextFadeStart(after: t0 + 0.5) == t0 + 3)
        #expect(marks.nextFadeStart(after: t0 + 3.2) == t0 + 4)
        #expect(marks.nextFadeStart(after: t0 + 5) == nil)
    }

    @Test func spotlightsFadeAsOneLayer() {
        var marks = LiveMarks()
        let full = spotlight(0), half = spotlight(20)
        marks.add(half, finishedAt: t0)
        marks.add(full, finishedAt: t0 + 1)
        marks.add(box(40), finishedAt: t0 + 1)
        let both = LiveMarks.spotlightDim(marks.visible(at: t0 + 3.3))
        #expect(isClose(both.opacity, to: 1))
        #expect(both.holes == [CGRect(x: 20, y: 0, width: 10, height: 10), CGRect(x: 0, y: 0, width: 10, height: 10)])

        var one = LiveMarks()
        one.add(half, finishedAt: t0)
        let dim = LiveMarks.spotlightDim(one.visible(at: t0 + 3.3))
        #expect(isClose(dim.opacity, to: 0.5))
        #expect(dim.holes == [CGRect(x: 20, y: 0, width: 10, height: 10)])

        let none = LiveMarks.spotlightDim([LiveMarks.Visible(mark: box(), opacity: 1)])
        #expect(none == LiveMarks.SpotlightDim(opacity: 0, holes: []))
    }
}
