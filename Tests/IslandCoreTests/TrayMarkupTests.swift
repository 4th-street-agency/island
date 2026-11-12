import Foundation
import Testing
@testable import IslandCore

/// The selection bar's Markup button (Isaac 2026-11-12): it shows for exactly one selected image, never a movie.
@Suite struct TrayMarkupTests {
    let now = Date(timeIntervalSince1970: 0)

    @Test func oneSelectedImageIsTheTarget() {
        let shot = TrayItem(kind: .image, name: "Screenshot.png", addedAt: now)
        #expect(TrayItem.markupTarget([shot]) == shot)
    }

    @Test func nothingSelectedHasNoTarget() {
        #expect(TrayItem.markupTarget([]) == nil)
    }

    @Test func twoImagesHaveNoTarget() {
        let a = TrayItem(kind: .image, name: "a.png", addedAt: now)
        let b = TrayItem(kind: .image, name: "b.png", addedAt: now)
        #expect(TrayItem.markupTarget([a, b]) == nil)
    }

    @Test func aMovieOrAFileHasNoTarget() {
        #expect(TrayItem.markupTarget([TrayItem(kind: .image, name: "Recording.mov", addedAt: now)]) == nil)
        #expect(TrayItem.markupTarget([TrayItem(kind: .file, name: "notes.pdf", addedAt: now)]) == nil)
        #expect(TrayItem.markupTarget([TrayItem(kind: .text, name: "Text", text: "hi", addedAt: now)]) == nil)
    }
}
