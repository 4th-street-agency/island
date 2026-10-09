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

public enum BreakMusicPolicy {
    /// At a break's start. Pause leaves "is anything playing" to the existing Now Playing check.
    public static func atBreakStart(_ setting: BreakMusic, othersPlaying: Bool) -> BreakMusicAction {
        switch setting {
        case .muffle: return othersPlaying ? .muffle : .none
        case .pause: return .pause
        case .keepPlaying: return .none
        }
    }
}
