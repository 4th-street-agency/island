import Foundation
import Testing
@testable import IslandCore

@Suite struct ClipboardSearchTests {
    let t0 = Date(timeIntervalSince1970: 1_792_000_000)

    var entries: [ClipEntry] {
        [
            ClipEntry.textEntry("Quarterly numbers for Café Nord\nsecond line", sourceApp: "com.apple.Notes", at: t0),
            ClipEntry.textEntry("https://example.com/report", sourceApp: "com.google.Chrome", at: t0 - 1),
            ClipEntry(kind: .image, sourceApp: "com.tinyspeck.slackmacgap", copiedAt: t0 - 2),
            ClipEntry(kind: .files, files: ["/Users/isaac/Desktop/invoice-march.pdf", "/Users/isaac/Desktop/logo.png"],
                      sourceApp: "com.apple.finder", copiedAt: t0 - 3),
        ]
    }

    func names(_ result: [ClipEntry]) -> [ClipEntry.Kind] { result.map(\.kind) }

    @Test func anEmptyQueryKeepsEverythingInOrder() {
        let all = entries
        #expect(ClipboardSearch.filter(all, query: "", kind: .all) == all)
        #expect(ClipboardSearch.filter(all, query: "   ", kind: .all) == all)
    }

    @Test func matchesPreviewTextIgnoringCaseAndAccents() {
        #expect(names(ClipboardSearch.filter(entries, query: "cafe", kind: .all)) == [.text])
        #expect(names(ClipboardSearch.filter(entries, query: "QUARTERLY", kind: .all)) == [.text])
        // Only the preview (the first line) is searched.
        #expect(ClipboardSearch.filter(entries, query: "second line", kind: .all).isEmpty)
    }

    @Test func matchesFileNames() {
        #expect(names(ClipboardSearch.filter(entries, query: "invoice", kind: .all)) == [.files])
        #expect(names(ClipboardSearch.filter(entries, query: "logo.png", kind: .all)) == [.files])
    }

    @Test func matchesTheSourceAppByIdOrName() {
        #expect(names(ClipboardSearch.filter(entries, query: "slack", kind: .all)) == [.image])
        let appName: (String) -> String? = { $0 == "com.apple.Notes" ? "Notes" : nil }
        #expect(names(ClipboardSearch.filter(entries, query: "notes", kind: .all, appName: appName)) == [.text])
    }

    @Test func everyWordMustMatchSomewhere() {
        #expect(names(ClipboardSearch.filter(entries, query: "invoice finder", kind: .all)) == [.files])
        #expect(ClipboardSearch.filter(entries, query: "invoice chrome", kind: .all).isEmpty)
    }

    @Test func kindChipsNarrowTheList() {
        #expect(ClipKindFilter.allCases.map(\.title) == ["All", "Text", "Links", "Images", "Files"])
        #expect(names(ClipboardSearch.filter(entries, query: "", kind: .text)) == [.text])
        #expect(names(ClipboardSearch.filter(entries, query: "", kind: .links)) == [.link])
        #expect(names(ClipboardSearch.filter(entries, query: "", kind: .images)) == [.image])
        #expect(names(ClipboardSearch.filter(entries, query: "", kind: .files)) == [.files])
        #expect(ClipboardSearch.filter(entries, query: "example", kind: .text).isEmpty)
    }

    @Test func arrowKeysMoveThroughTheList() {
        let ids = [UUID(), UUID(), UUID()]
        #expect(ClipboardSearch.move(from: nil, by: 1, in: ids) == ids[0])
        #expect(ClipboardSearch.move(from: nil, by: -1, in: ids) == ids[2])
        #expect(ClipboardSearch.move(from: ids[0], by: 1, in: ids) == ids[1])
        #expect(ClipboardSearch.move(from: ids[2], by: 1, in: ids) == ids[2])
        #expect(ClipboardSearch.move(from: ids[0], by: -1, in: ids) == ids[0])
        // The chosen row was filtered away: start again from the top.
        #expect(ClipboardSearch.move(from: UUID(), by: 1, in: ids) == ids[0])
        #expect(ClipboardSearch.move(from: nil, by: 1, in: []) == nil)
    }
}
