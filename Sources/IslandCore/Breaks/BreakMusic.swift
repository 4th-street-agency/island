import Foundation

/// What a break does to the music (`breaks.music`, 2026-10-09 muffle spec).
public enum BreakMusic: String, CaseIterable, Sendable {
    case muffle, pause, keepPlaying

    public var title: String {
        switch self {
        case .muffle: return "Muffle"
        case .pause: return "Pause"
        case .keepPlaying: return "Keep playing"
        }
    }

    /// The stored choice; with none, the old "Pause media during breaks" switch decides: off keeps playing.
    public static func setting(stored: String, legacyPauseMedia: Bool?) -> BreakMusic {
        if let choice = BreakMusic(rawValue: stored) { return choice }
        return legacyPauseMedia == false ? .keepPlaying : .muffle
    }
}

public enum BreakMusicAction: Equatable, Sendable {
    case muffle, pause, none
}

/// What a second of silence from the muffle's tap means.
public enum MuffleSilence: Equatable, Sendable {
    /// Music is playing but the tap hears nothing: the permission is missing. Pause instead and say so in Settings.
    case notAllowed
    /// Nothing audible was playing (an app holding a silent output open): let go quietly.
    case nothingAudible
}

/// What happens to a muffled break's music when the break ends.
public enum BreakEndMusic: Equatable, Sendable {
    /// A call ended the break: pause the Now Playing app, then come up, so the music never returns into the call.
    case pauseThenComeUp
    case comeUp
    case nothing
}

public enum BreakMusicPolicy {
    /// Isaac 2026-10-10 (B): a call keeps the music paused, as it did before Muffle.
    public static func atBreakEnd(wasMuffling: Bool, endedByCall: Bool) -> BreakEndMusic {
        guard wasMuffling else { return .nothing }
        return endedByCall ? .pauseThenComeUp : .comeUp
    }

    /// How long Settings' Test the muffle muffles for (stress test 2026-10-30).
    public static let muffleTestSeconds: TimeInterval = 5

    /// What the Test the muffle row says after the button: nothing once it is muffling (the macOS prompt, then the
    /// permission line, answer it), and a request for music when nothing was playing to muffle.
    public static func muffleTestNote(started: Bool) -> String? {
        started ? nil : "Play some music first"
    }

    /// After the tap's first second gave only silence.
    public static func afterSilence(nowPlayingIsPlaying: Bool) -> MuffleSilence {
        nowPlayingIsPlaying ? .notAllowed : .nothingAudible
    }

    /// At a break's start. Pause leaves "is anything playing" to the existing Now Playing check. Muffle with nothing
    /// local to tap but Now Playing playing (AirPlay, Spotify Connect) pauses, as before Muffle (final review).
    public static func atBreakStart(_ setting: BreakMusic, othersPlaying: Bool, nowPlayingIsPlaying: Bool) -> BreakMusicAction {
        switch setting {
        case .muffle: return othersPlaying ? .muffle : (nowPlayingIsPlaying ? .pause : .none)
        case .pause: return .pause
        case .keepPlaying: return .none
        }
    }
}
