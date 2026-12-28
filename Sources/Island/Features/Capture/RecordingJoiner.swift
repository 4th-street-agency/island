import AVFoundation
import IslandCore
import os

/// Joins a recording's parts into one MP4 without re-encoding (Mic button fix, Isaac 2026-12-28: "yes, fix the Mic
/// button next"). The layout is `RecordingJoin.plan`'s; this only reads the files and writes the result.
enum RecordingJoiner {
    private struct Loaded {
        let url: URL
        let video: AVAssetTrack?
        let audio: [AVAssetTrack]
        let layout: RecordingJoin.Part
    }

    /// Writes the parts that play into `destination` through `temporary`, and removes the parts once the join plays.
    /// Returns `[destination]`, or, if the join failed, the parts that play, so nothing recorded is lost.
    static func join(_ parts: [URL], into destination: URL, through temporary: URL, log: Logger) async -> [URL] {
        var loaded: [Loaded] = []
        for url in parts {
            if let part = await load(url) { loaded.append(part) } else {
                log.error("record.partUnplayable \(url.lastPathComponent, privacy: .public)")
            }
        }
        guard loaded.count > 1 else { return loaded.map(\.url) }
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
                }
            }
            if let first = loaded.first?.video { video.preferredTransform = try await first.load(.preferredTransform) }
            try? FileManager.default.removeItem(at: temporary)
            guard let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)
            else { throw CocoaError(.featureUnsupported) }
            try await export.export(to: temporary, as: .mp4)
            let check = await RecordingFlow.inspect(temporary)
            guard check.plays else { throw CocoaError(.fileReadCorruptFile) }
            if FileManager.default.fileExists(atPath: destination.path) {
                _ = try FileManager.default.replaceItemAt(destination, withItemAt: temporary)
            } else {
                try FileManager.default.moveItem(at: temporary, to: destination)
            }
            for url in parts where url != destination { try? FileManager.default.removeItem(at: url) }
            log.info("""
                record.joined parts=\(loaded.count, privacy: .public) \
                seconds=\(check.seconds ?? -1, privacy: .public) planned=\(plan.duration.seconds, privacy: .public)
                """)
            return [destination]
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            log.error("record.joinFailed \(String(describing: error), privacy: .public)")
            return loaded.map(\.url)
        }
    }

    /// A part that plays, with its tracks and where they lie; nil if it does not play or has no video.
    private static func load(_ url: URL) async -> Loaded? {
        let asset = AVURLAsset(url: url)
        guard let (playable, duration) = try? await asset.load(.isPlayable, .duration),
              RecordingFile.plays(isPlayable: playable, seconds: duration.seconds),
              let video = try? await asset.loadTracks(withMediaType: .video).first,
              let videoRange = try? await video.load(.timeRange)
        else { return nil }
        var tracks: [AVAssetTrack] = []
        var layout: [RecordingJoin.Audio] = []
        for track in (try? await asset.loadTracks(withMediaType: .audio)) ?? [] {
            guard let (range, formats) = try? await track.load(.timeRange, .formatDescriptions) else { continue }
            tracks.append(track)
            layout.append(RecordingJoin.Audio(range: range, format: format(formats)))
        }
        return Loaded(url: url, video: video, audio: tracks, layout: RecordingJoin.Part(video: videoRange, audio: layout))
    }

    /// "format-rate-channels", so sound of one kind shares a track and the microphone next to system sound does not.
    private static func format(_ descriptions: [CMFormatDescription]) -> String {
        guard let first = descriptions.first,
              let basic = CMAudioFormatDescriptionGetStreamBasicDescription(first)?.pointee else { return "unknown" }
        return "\(basic.mFormatID)-\(Int(basic.mSampleRate))-\(basic.mChannelsPerFrame)"
    }
}
