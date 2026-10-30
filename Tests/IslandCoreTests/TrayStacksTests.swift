import Foundation
import Testing
@testable import IslandCore

@Suite struct TrayStacksTests {
    let start = Date(timeIntervalSince1970: 1_791_200_000)

    /// Newest first, as the tray holds them: `ages` are seconds before `start`.
    func shots(_ ages: [TimeInterval], name: String = "Island Capture x.png") -> [TrayItem] {
        ages.map { TrayItem(kind: .image, name: name, storedPath: "a/b.png", addedAt: start - $0) }
    }

    @Test func screenshotsAreIslandCapturesAndMacOSScreenshots() {
        func item(_ name: String, _ kind: TrayItem.Kind = .image) -> TrayItem {
            TrayItem(kind: kind, name: name, addedAt: start)
        }
        #expect(TrayStacks.isScreenshot(item("Island Capture 2026-10-05 at 14.03.22.png")))
        #expect(TrayStacks.isScreenshot(item("Island Capture 2026-10-05 at 14.03.22 edited.png")))
        #expect(TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22.png")))
        #expect(TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22 edited.png")))
        #expect(!TrayStacks.isScreenshot(item("Image.png")))
        #expect(!TrayStacks.isScreenshot(item("Screenshot 2026-10-05 at 14.03.22.png", .file)))
    }

    @Test func screenshotsUpToTwoMinutesApartStack() {
        let items = shots([0, 120, 240])
        let entries = TrayStacks.entries(items)
        #expect(entries == [.stack(items)])
        #expect(entries[0].id == items[0].id)
    }

    @Test func aLongerGapStartsANewGroup() {
        let items = shots([0, 60, 181, 200])
        #expect(TrayStacks.entries(items) == [.stack(Array(items[0...1])), .stack(Array(items[2...3]))])
    }

    @Test func aLoneScreenshotIsASingleCard() {
        let items = shots([0, 500, 1000])
        #expect(TrayStacks.entries(items) == items.map { .single($0) })
    }

    @Test func anyOtherItemBreaksARun() {
        var items = shots([0, 30])
        let pdf = TrayItem(kind: .file, name: "invoice.pdf", storedPath: "c/invoice.pdf", addedAt: start - 40)
        items.append(pdf)
        items += shots([50, 60])
        #expect(TrayStacks.entries(items) == [.stack(Array(items[0...1])), .single(pdf), .stack(Array(items[3...4]))])
    }

    @Test func aLongChainOfCloseScreenshotsIsOneStack() {
        let items = shots((0..<10).map { TimeInterval($0) * 100 })
        #expect(TrayStacks.entries(items).count == 1)
        #expect(TrayStacks.entries(items)[0].items.count == 10)
    }

    @Test func otherImagesNeverStack() {
        let items = shots([0, 10], name: "Image.png")
        #expect(TrayStacks.entries(items) == items.map { .single($0) })
    }

    @Test func screenRecordingsNeverStack() {
        // Older trays saved recordings as images; they still stay out of stacks.
        let items = shots([0, 10], name: "Screen Recording 2026-10-05 at 14.03.22.mov")
        #expect(!TrayStacks.isScreenshot(items[0]))
        #expect(TrayStacks.entries(items) == items.map { .single($0) })
    }

    @Test func aStackIsOpenWhenAnyOfItsIdsIsOpen() {
        let items = shots([0, 30, 60])
        let entry = TrayStacks.entries(items)[0]
        #expect(!TrayStacks.isOpen(entry, in: []))
        #expect(TrayStacks.isOpen(entry, in: [items[2].id]))
        #expect(TrayStacks.isOpen(entry, in: TrayStacks.opening(entry, in: [])))
        #expect(TrayStacks.opening(entry, in: []) == Set(entry.ids))
        #expect(TrayStacks.closing(entry, in: Set(entry.ids)).isEmpty)
    }

    @Test func aNewCaptureJoiningAnOpenStackKeepsItOpen() {
        let items = shots([30, 60])
        let open = TrayStacks.opening(TrayStacks.entries(items)[0], in: [])
        let newer = shots([0])
        let entries = TrayStacks.entries(newer + items)
        #expect(entries.count == 1)
        #expect(TrayStacks.isOpen(entries[0], in: open))
        // Pruning takes in the newcomer, so the stack stays open under every id it has now.
        #expect(TrayStacks.pruned(open, entries: entries) == Set(entries[0].ids))
    }

    @Test func pruningDropsIdsThatAreNoLongerAnOpenStack() {
        let items = shots([0, 30])
        let open = TrayStacks.opening(TrayStacks.entries(items)[0], in: [])
        // One screenshot left the tray: the other is a single card now and its id must not reopen a stack later.
        let left = [items[0]]
        #expect(TrayStacks.pruned(open, entries: TrayStacks.entries(left)).isEmpty)
        // Gone altogether.
        #expect(TrayStacks.pruned(open, entries: []).isEmpty)
    }
}
