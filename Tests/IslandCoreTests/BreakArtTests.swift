import Foundation
import Testing
@testable import IslandCore

/// A repeatable generator so shuffles can be tested.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct BreakArtTests {
    @Test func theCatalogIsTheTwelveSubjectsInOrder() {
        #expect(BreakArt.slugs == ["alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten", "dolomites",
                                   "patagonia", "ha-long-bay", "highlands", "desert-rider", "santorini", "iceland-falls"])
        #expect(Set(BreakArt.slugs).count == 12)
        #expect(BreakArt.contains("lofoten"))
        #expect(!BreakArt.contains("nowhere"))
    }

    @Test func theSettingDefaultsToLandscapes() {
        #expect(BreakBackground.prefDefault == .landscapes)
        #expect(BreakBackground.allCases.map(\.title) == ["Landscapes", "Your photos", "Dimmed desktop"])
        #expect(BreakBackground(rawValue: "dimmedDesktop") == .dimmedDesktop)
        #expect(SettingsPage.placement(of: .breaksBackground) == .control(.breaks))
        #expect(SettingsPage.placement(of: .breaksArtQueue) == .stored(.breaks))
    }

    @Test func noDriftWithReduceMotion() {
        #expect(abs(BreakArt.driftScale(progress: 1, reduceMotion: false) - 1.03) < 1e-9)
        #expect(abs(BreakArt.driftScale(progress: 0.5, reduceMotion: false) - 1.015) < 1e-9)
        #expect(abs(BreakArt.driftScale(progress: 2, reduceMotion: false) - 1.03) < 1e-9)
        #expect(BreakArt.driftScale(progress: 1, reduceMotion: true) == 1)
    }

    /// The slow zoom is a setting (Isaac 2026-10-09), on by default; off keeps the landscape still.
    @Test func theZoomCanBeTurnedOff() {
        #expect(BreakArt.driftScale(progress: 1, reduceMotion: false, zoom: false) == 1)
        #expect(abs(BreakArt.driftScale(progress: 1, reduceMotion: false, zoom: true) - 1.03) < 1e-9)
        #expect(SettingsPage.placement(of: .breaksArtZoom) == .control(.breaks))
    }

    /// Glass A (Isaac 2026-10-09): ink text on light frosted glass reads at 4.5:1 or better over any image, black
    /// included, so no image needs darkening.
    @Test func inkOnGlassReadsOverAnyImage() {
        for behind in [0.0, 0.05, 0.2, 0.5, 1.0] {
            #expect(BreakArt.inkContrast(behind: behind) >= 4.5, "behind \(behind)")
        }
        #expect(BreakArt.inkContrast(behind: 1) > BreakArt.inkContrast(behind: 0))
        #expect(BreakArt.inkHex == "#17264D" && BreakArt.glassTintHex == "#FAF5E8" && BreakArt.glassTintOpacity == 0.62)
    }

    @Test func everyImageIsCommitted() {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Resources/BreakArt").standardized
        for slug in BreakArt.slugs {
            let file = folder.appendingPathComponent("\(slug).\(BreakArt.fileExtension)")
            #expect(FileManager.default.fileExists(atPath: file.path), "\(slug) has no image")
        }
    }

    @Test func everyImageShowsBeforeAnyRepeats() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 1)
        let first = (0..<12).compactMap { _ in rotation.next(using: &rng) }
        #expect(Set(first) == Set(BreakArt.slugs))
    }

    @Test func aReshuffleNeverRepeatsTheLastImage() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 7)
        var previous: String?
        for _ in 0..<(12 * 40) {
            let slug = rotation.next(using: &rng)
            #expect(slug != nil && slug != previous)
            previous = slug
        }
    }

    @Test func peekShowsTheNextWithoutTakingIt() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 3)
        _ = rotation.next(using: &rng)
        let peeked = rotation.peek(using: &rng)
        #expect(rotation.peek(using: &rng) == peeked)
        #expect(rotation.next(using: &rng) == peeked)
        // Peeking across the end of a pass refills, and the next pass still honours the no-repeat rule.
        var full = BreakArtRotation()
        let pass = (0..<12).compactMap { _ in full.next(using: &rng) }
        let upcoming = full.peek(using: &rng)
        #expect(upcoming != pass.last)
        #expect(full.next(using: &rng) == upcoming)
    }

    @Test func theOrderSurvivesSavingAndRestoring() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 11)
        for _ in 0..<5 { _ = rotation.next(using: &rng) }
        var restored = BreakArtRotation(stored: rotation.stored)
        var otherRng = SeededGenerator(state: 99)
        let rest = (0..<7).compactMap { _ in rotation.next(using: &rng) }
        let restoredRest = (0..<7).compactMap { _ in restored.next(using: &otherRng) }
        #expect(rest == restoredRest)
    }

    @Test func restoresFromGarbageAndUnknownSlugs() {
        var rng = SeededGenerator(state: 5)
        var mixed = BreakArtRotation(stored: "ghost|lofoten,ghost,alps-lake,lofoten")
        #expect(mixed.last == nil)
        #expect(mixed.next(using: &rng) == "lofoten")
        #expect(mixed.next(using: &rng) == "alps-lake")
        #expect(BreakArt.slugs.contains(mixed.next(using: &rng) ?? ""))
        for garbage in ["", "|||", ",,,", "not a queue", "|"] {
            var rotation = BreakArtRotation(stored: garbage)
            #expect(BreakArt.slugs.contains(rotation.next(using: &rng) ?? ""))
        }
        var empty = BreakArtRotation(catalog: [], stored: "")
        #expect(empty.next(using: &rng) == nil)
    }
}

/// The break screen's progress bar glides instead of stepping each second (Isaac 2026-10-09).
@Suite struct BreakBarTests {
    let start = Date(timeIntervalSinceReferenceDate: 1000)

    @Test func theFractionRunsFromStartToEnd() {
        let end = start.addingTimeInterval(40)
        #expect(BreakBar.fraction(startedAt: start, endsAt: end, at: start) == 0)
        #expect(BreakBar.fraction(startedAt: start, endsAt: end, at: start.addingTimeInterval(10)) == 0.25)
        #expect(BreakBar.fraction(startedAt: start, endsAt: end, at: end.addingTimeInterval(5)) == 1)
        #expect(BreakBar.fraction(startedAt: start, endsAt: start, at: start) == 1)
    }

    /// Each tick heads for where the break will be a second later, over that second, so the bar never stops.
    @Test func eachTickGlidesToTheNextSecond() {
        let end = start.addingTimeInterval(40)
        #expect(BreakBar.glideTarget(startedAt: start, endsAt: end, at: start) == 0.025)
        #expect(BreakBar.glideTarget(startedAt: start, endsAt: end, at: start.addingTimeInterval(39)) == 1)
        #expect(BreakBar.glideTarget(startedAt: start, endsAt: end, at: end) == 1)
        #expect(BreakBar.glideDuration == 1)
    }
}
