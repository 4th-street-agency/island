import AVFoundation
import Foundation

/// Joins a recording's parts into one MP4 without re-encoding (Mic button fix, Isaac 2026-12-28: "yes, fix the Mic
/// button next"). The layout is `RecordingJoin.plan`'s; this reads the files and writes the result.
public enum RecordingJoiner {
    public struct Result: Equatable, Sendable {
        /// The joined file, or the parts that play side by side when they could not be joined.
        public var files: [URL]
        /// Parts that did not play and are not in `files`. Left on disk, for the launch sweep.
        public var lost: [URL]
    }

    private struct Loaded {
        let url: URL
        /// Held so its tracks stay valid: a track only holds its asset weakly.
        let asset: AVURLAsset
        let video: AVAssetTrack?
        let audio: [AVAssetTrack]
        let layout: RecordingJoin.Part
    }

    /// Writes the parts that play into `destination` through `temporary`, and removes those parts once the join plays.
    /// Nothing that plays is lost: if the join fails, the result is the parts that play.
    public static func join(_ parts: [URL], into destination: URL, through temporary: URL,
                            log: (String) -> Void = { _ in }) async -> Result {
        var loaded: [Loaded] = []
        var lost: [URL] = []
        for url in parts {
            if let part = await load(url) { loaded.append(part) } else {
                lost.append(url)
                log("record.partUnplayable \(url.lastPathComponent)")
            }
        }
        guard loaded.count > 1 else { return Result(files: loaded.map(\.url), lost: lost) }
        // The join takes the recording's name. If that part did not play, it moves aside first, so it is still on disk
        // for the launch sweep (second audit, 2026-12-28).
        if let index = lost.firstIndex(of: destination) {
            let aside = destination.deletingLastPathComponent()
                .appendingPathComponent("\(destination.deletingPathExtension().lastPathComponent) part 1.mp4")
            guard (try? FileManager.default.moveItem(at: destination, to: aside)) != nil else {
                return Result(files: loaded.map(\.url), lost: lost)
            }
            lost[index] = aside
        }
        let plan = RecordingJoin.plan(loaded.map(\.layout))
        do {
            let composition = AVMutableComposition()
            guard let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
            else { throw CocoaError(.featureUnsupported) }
            let audio = try (0..<plan.audioTracks).map { _ in
                guard let track = composition.addMutableTrack(withMediaType: .audio,
                                                              preferredTrackID: kCMPersistentTrackID_Invalid)
                else { throw CocoaError(.featureUnsupported) }
                return track
            }
            func target(_ track: RecordingJoin.Track) -> AVMutableCompositionTrack {
                switch track {
                case .video: return video
                case .audio(let index): return audio[index]
                }
            }
            for step in plan.steps {
                switch step {
                case let .media(part, source, track, range, at):
                    let from = track == .video ? loaded[part].video : loaded[part].audio[source]
                    guard let from else { continue }
                    try target(track).insertTimeRange(range, of: from, at: at)
                case let .empty(track, range):
                    target(track).insertEmptyTimeRange(range)
                case let .hold(part, range, at, until):
                    guard let from = loaded[part].video else { continue }
                    var time = at
                    while time < until {
                        let piece = CMTimeRange(start: range.start, duration: min(range.duration, until - time))
                        try video.insertTimeRange(piece, of: from, at: time)
                        time = time + piece.duration
                    }
                }
            }
            if let first = loaded.first?.video { video.preferredTransform = try await first.load(.preferredTransform) }
            try? FileManager.default.removeItem(at: temporary)
            guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
            else { throw CocoaError(.featureUnsupported) }
            try await export.export(to: temporary, as: .mp4)
            let joined = AVURLAsset(url: temporary)
            let (playable, length) = try await joined.load(.isPlayable, .duration)
            guard RecordingFile.plays(isPlayable: playable, seconds: length.seconds) else { throw CocoaError(.fileReadCorruptFile) }
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            for part in loaded where part.url != destination { try? FileManager.default.removeItem(at: part.url) }
            log("record.joined parts=\(loaded.count) seconds=\(length.seconds) planned=\(plan.duration.seconds)")
            return Result(files: [destination], lost: lost)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            log("record.joinFailed \(String(describing: error))")
            return Result(files: loaded.map(\.url), lost: lost)
        }
    }

    /// A part that plays, with its tracks and where they lie; nil if it does not play or has no video.
    private static func load(_ url: URL) async -> Loaded? {
        let asset = AVURLAsset(url: url)
        guard let (playable, duration) = try? await asset.load(.isPlayable, .duration),
              RecordingFile.plays(isPlayable: playable, seconds: duration.seconds),
              let video = try? await asset.loadTracks(withMediaType: .video).first,
              let videoRange = await pictures(of: video)
        else { return nil }
        var tracks: [AVAssetTrack] = []
        var layout: [RecordingJoin.Audio] = []
        for track in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] {
            guard let (range, formats) = try? await track.load(.timeRange, .formatDescriptions) else { continue }
            tracks.append(track)
            layout.append(RecordingJoin.Audio(range: range, format: format(formats)))
        }
        return Loaded(url: url, asset: asset, video: video, audio: tracks, layout: RecordingJoin.Part(video: videoRange, audio: layout))
    }

    /// Where a video track really has pictures: from its first to its last edit with media. Its `timeRange` also
    /// counts an empty stretch before the first frame (a still screen at the start of a part writes none), which would
    /// leave no picture after a Mic press instead of the last one held (third audit, 2026-12-28).
    private static func pictures(of track: AVAssetTrack) async -> CMTimeRange? {
        guard let range = try? await track.load(.timeRange) else { return nil }
        guard let segments = try? await track.load(.segments) else { return range }
        let filled = segments.filter { !$0.isEmpty }.map(\.timeMapping.target)
        guard let first = filled.first, let last = filled.last else { return nil }
        return CMTimeRange(start: first.start, end: last.end)
    }

    /// "format-rate-channels", so sound of one kind shares a track and the microphone next to system sound does not.
    private static func format(_ descriptions: [CMFormatDescription]) -> String {
        guard let first = descriptions.first,
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee else { return "unknown" }
        return "\(basic.mFormatID)-\(Int(basic.mSampleRate))-\(basic.mChannelsPerFrame)"
    }
}
