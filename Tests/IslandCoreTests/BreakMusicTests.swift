import Testing
@testable import IslandCore

@Suite struct BreakMusicTests {
    @Test func theChoicesAndTheirNames() {
        #expect(BreakMusic.allCases == [.muffle, .pause, .keepPlaying])
        #expect(BreakMusic.allCases.map(\.title) == ["Muffle", "Pause", "Keep playing"])
    }

    @Test func theOldSwitchCarriesOver() {
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: nil) == .muffle)
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: true) == .muffle)
        #expect(BreakMusic.setting(stored: "", legacyPauseMedia: false) == .keepPlaying)
        #expect(BreakMusic.setting(stored: "pause", legacyPauseMedia: false) == .pause)
        #expect(BreakMusic.setting(stored: "garbage", legacyPauseMedia: nil) == .muffle)
    }

    @Test func whatABreakDoesToTheMusic() {
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: true) == .muffle)
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: false) == .none)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: true) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: false) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.keepPlaying, othersPlaying: true) == .none)
    }
}

/// A second of silence from the tap means "not allowed" only when music is known to be playing; apps that hold a
/// silent output open (Electron helpers) would otherwise mark the permission denied and pause for nothing.
@Suite struct MuffleSilenceTests {
    @Test func silenceWhileMusicPlaysMeansNotAllowed() {
        #expect(BreakMusicPolicy.afterSilence(nowPlayingIsPlaying: true) == .notAllowed)
    }

    @Test func silenceWithNothingPlayingIsJustSilence() {
        #expect(BreakMusicPolicy.afterSilence(nowPlayingIsPlaying: false) == .nothingAudible)
    }
}
