import Foundation
import Testing
@testable import IslandCore

/// The order Your photos rotates through a source (Isaac 2026-12-10: "for island, lets add the option to rotate
/// images from my photos library instead of the generated set we currently use"): a shuffled pass, then another that
/// never opens with the photo just shown, kept as one short string.
@Suite struct PhotoRotationTests {
    func takes(_ rotation: inout PhotoRotation, _ n: Int, count: Int, source: String = "favorites",
               _ generator: inout SeededGenerator) -> [Int] {
        (0..<n).compactMap { _ in rotation.next(count: count, source: source, using: &generator) }
    }

    @Test func aPassShowsEveryPhotoOnce() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 1)
        let pass = takes(&rotation, 10, count: 10, &generator)
        #expect(Set(pass) == Set(0..<10))
        #expect(pass.count == 10)
    }

    @Test func peekDoesNotTake() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 2)
        let peeked = rotation.peek(count: 10, source: "favorites", using: &generator)
        #expect(rotation.peek(count: 10, source: "favorites", using: &generator) == peeked)
        #expect(rotation.next(count: 10, source: "favorites", using: &generator) == peeked)
    }

    @Test func theSameStoredValueGivesTheSameOrder() {
        var first = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 3)
        _ = takes(&first, 3, count: 10, &generator)
        var second = PhotoRotation(stored: first.stored)
        var otherGenerator = SeededGenerator(state: 99)
        let a = takes(&first, 7, count: 10, &generator)
        let b = takes(&second, 7, count: 10, &otherGenerator)
        #expect(a == b)
    }

    @Test func aNewCountStartsANewPass() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 4)
        _ = takes(&rotation, 3, count: 10, &generator)
        let pass = takes(&rotation, 11, count: 11, &generator)
        #expect(Set(pass) == Set(0..<11))
    }

    @Test func aNewSourceStartsANewPass() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 5)
        _ = takes(&rotation, 4, count: 8, source: "favorites", &generator)
        let pass = takes(&rotation, 8, count: 8, source: "album:A", &generator)
        #expect(Set(pass) == Set(0..<8))
    }

    @Test func aNewPassNeverStartsWithTheLastPhoto() {
        for seed in UInt64(0)..<200 {
            var rotation = PhotoRotation(stored: "")
            var generator = SeededGenerator(state: seed)
            let both = takes(&rotation, 6, count: 5, &generator)
            #expect(both[5] != both[4], "seed \(seed)")
        }
    }

    @Test func anEmptySourceHasNothing() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 6)
        #expect(rotation.next(count: 0, source: "favorites", using: &generator) == nil)
        #expect(rotation.peek(count: 0, source: "favorites", using: &generator) == nil)
        #expect(rotation.stored == "")
    }

    @Test func oneCandidateIsAlwaysIt() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 7)
        for _ in 0..<3 { #expect(rotation.next(count: 1, source: "favorites", using: &generator) == 0) }
    }

    @Test func garbageStoredStartsFresh() {
        var rotation = PhotoRotation(stored: "x|y")
        var generator = SeededGenerator(state: 8)
        let index = rotation.next(count: 3, source: "favorites", using: &generator)
        #expect(index.map { (0..<3).contains($0) } == true)
    }

    @Test func theStoredValueStaysShort() {
        var rotation = PhotoRotation(stored: "")
        var generator = SeededGenerator(state: 9)
        _ = takes(&rotation, 20, count: 50_000, &generator)
        #expect(rotation.stored.count < 80)
    }
}

/// Which art a break shows with Your photos chosen: the prepared photo, else a landscape.
@Suite struct BreakArtChoiceTests {
    @Test func landscapesTakeALandscape() {
        #expect(BreakArtChoice.key(background: .landscapes, photo: "photo:X", landscape: { "lofoten" }) == "lofoten")
    }

    @Test func photosShowThePreparedPhoto() {
        #expect(BreakArtChoice.key(background: .photos, photo: "photo:X", landscape: { "lofoten" }) == "photo:X")
    }

    @Test func photosWithoutAPreparedPhotoFallBackToALandscape() {
        #expect(BreakArtChoice.key(background: .photos, photo: nil, landscape: { "lofoten" }) == "lofoten")
    }

    @Test func theDimmedDesktopHasNoArt() {
        var called = false
        let key = BreakArtChoice.key(background: .dimmedDesktop, photo: "photo:X", landscape: { called = true; return "lofoten" })
        #expect(key == nil)
        #expect(!called)
    }
}

/// How a photo is named among the break art.
@Suite struct PhotoArtKeyTests {
    @Test func keysRoundTrip() {
        let key = PhotoArt.key(localIdentifier: "ABC/L0/001")
        #expect(key == "photo:ABC/L0/001")
        #expect(PhotoArt.localIdentifier(fromKey: key) == "ABC/L0/001")
        #expect(PhotoArt.localIdentifier(fromKey: "alps-lake") == nil)
    }
}
