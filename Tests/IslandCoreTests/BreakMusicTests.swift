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
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: true, nowPlayingIsPlaying: true) == .muffle)
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: false, nowPlayingIsPlaying: false) == .none)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: true, nowPlayingIsPlaying: true) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.pause, othersPlaying: false, nowPlayingIsPlaying: false) == .pause)
        #expect(BreakMusicPolicy.atBreakStart(.keepPlaying, othersPlaying: true, nowPlayingIsPlaying: true) == .none)
    }

    /// Final review: music on a remote speaker (AirPlay, Spotify Connect) has no local process to tap; it pauses,
    /// as it did before Muffle, instead of playing through the break at full volume.
    @Test func remoteMusicPausesWhenThereIsNothingToMuffle() {
        #expect(BreakMusicPolicy.atBreakStart(.muffle, othersPlaying: false, nowPlayingIsPlaying: true) == .pause)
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

/// Isaac 2026-10-10 (B): a call that ends a muffled break pauses the music first, so it never comes back up into
/// the call; any other end just comes up.
@Suite struct BreakEndMusicTests {
    @Test func aCallPausesBeforeComingUp() {
        #expect(BreakMusicPolicy.atBreakEnd(wasMuffling: true, endedByCall: true) == .pauseThenComeUp)
    }

    @Test func anyOtherEndJustComesUp() {
        #expect(BreakMusicPolicy.atBreakEnd(wasMuffling: true, endedByCall: false) == .comeUp)
    }

    @Test func withNoMuffleThereIsNothingToDo() {
        #expect(BreakMusicPolicy.atBreakEnd(wasMuffling: false, endedByCall: true) == .nothing)
        #expect(BreakMusicPolicy.atBreakEnd(wasMuffling: false, endedByCall: false) == .nothing)
    }
}
