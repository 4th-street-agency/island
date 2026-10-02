import Foundation

public struct NowPlaying: Equatable, Sendable {
    public var title: String
    public var artist: String
    public var album: String
    /// nil for live streams and anything that does not report a length.
    public var duration: TimeInterval?
    /// Position at `timestamp`.
    public var elapsed: TimeInterval
    public var timestamp: Date
    public var playbackRate: Double
    public var isPlaying: Bool
    public var processID: Int32?
    public var artwork: Data?

    public init(title: String, artist: String, album: String, duration: TimeInterval?, elapsed: TimeInterval,
                timestamp: Date, playbackRate: Double, isPlaying: Bool, processID: Int32?, artwork: Data?) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.timestamp = timestamp
        self.playbackRate = playbackRate
        self.isPlaying = isPlaying
        self.processID = processID
        self.artwork = artwork
    }

    public var hasContent: Bool { !title.isEmpty }

    /// Position now, extrapolated while playing and clamped to the track length.
    public func elapsed(at now: Date) -> TimeInterval {
        var value = elapsed
        if isPlaying { value += now.timeIntervalSince(timestamp) * max(playbackRate, 0) }
        if let duration { value = min(value, duration) }
        return max(0, value)
    }

    public func progress(at now: Date) -> Double? {
        guard let duration, duration > 0 else { return nil }
        return elapsed(at: now) / duration
    }
}

public enum NowPlayingMessage: Equatable, Sendable {
    case state(NowPlaying)
    case clear
}

public enum NowPlayingDecoder {
    private struct Wire: Decodable {
        let type: String
        let title: String?
        let artist: String?
        let album: String?
        let duration: Double?
        let elapsed: Double?
        let rate: Double?
        let timestamp: Double?
        let playing: Bool?
        let pid: Int32?
        let artwork: String?
    }

    public static func decode(_ line: String) -> NowPlayingMessage? {
        guard let data = line.data(using: .utf8),
              let wire = try? JSONDecoder().decode(Wire.self, from: data) else { return nil }
        switch wire.type {
        case "clear":
            return .clear
        case "state":
            let duration = wire.duration.flatMap { $0 > 0 ? $0 : nil }
            return .state(NowPlaying(
                title: wire.title ?? "", artist: wire.artist ?? "", album: wire.album ?? "",
                duration: duration, elapsed: wire.elapsed ?? 0,
                timestamp: Date(timeIntervalSince1970: wire.timestamp ?? 0),
                playbackRate: wire.rate ?? 0, isPlaying: wire.playing ?? ((wire.rate ?? 0) > 0),
                processID: wire.pid, artwork: wire.artwork.flatMap { Data(base64Encoded: $0) }))
        default:
            return nil
        }
    }
}

public enum MediaCommand: Equatable, Sendable {
    case togglePlayPause, next, previous
    /// Play and pause on their own, for breaks (pause at the start, play after) where a toggle could start playback.
    case play, pause
    case seek(TimeInterval)

    public var wireLine: String {
        switch self {
        case .togglePlayPause: return "toggle"
        case .next: return "next"
        case .previous: return "previous"
        case .play: return "play"
        case .pause: return "pause"
        case .seek(let seconds): return "seek \(seconds)"
        }
    }
}
