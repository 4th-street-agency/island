import CoreMedia
import Foundation

/// One recording as the files it is written to (Mic button fix, Isaac 2026-12-28: "yes, fix the Mic button next").
/// Changing the stream's configuration ends the file being written ("In case client update the stream configuration
/// during recording, recording will be stopped as well", SCStream.h), so each Mic press closes the current part and
/// opens the next on the same stream; the parts are joined at the stop. With no press there is one part, named as the
/// recording always was.
public struct RecordingTake: Equatable, Sendable {
    /// What a part that finished writing means.
    public enum Finish: Equatable, Sendable {
        /// A stop or a switch closed it, or it was not the one being written.
        case expected
        /// The part being written finished by itself while recording: the rest of the recording would be lost.
        case endedEarly
    }

    public let name: String
    /// File names, in recording order. The last is the one being written (or about to be, during a switch).
    public private(set) var parts: [String]
    public private(set) var isSwitching = false
    public private(set) var isStopping = false
    private var finishedParts: Set<Int> = []

    public init(name: String) {
        self.name = name
        parts = [name]
    }

    /// Part 1 is the recording's own name; part n is "... part n.mp4", which the launch sweep recovers after a crash.
    public static func partName(_ name: String, index: Int) -> String {
        guard index > 0 else { return name }
        return "\(stem(name)) part \(index + 1).mp4"
    }

    /// Where the join is written before it takes the recording's name. Not "Island Recording ...", so the launch sweep
    /// never recovers a half written join next to the parts it came from.
    public var joinedName: String { "Joining \(name)" }

    public var needsJoin: Bool { parts.count > 1 }

    /// Every part has finished writing (a stop can go on to the join).
    public var allFinished: Bool { parts.indices.allSatisfy(finishedParts.contains) }

    /// A Mic press: the current part is about to be closed on purpose. Returns the next part's file name, or nil while a
    /// stop or another switch is under way.
    public mutating func beginSwitch() -> String? {
        guard !isSwitching, !isStopping else { return nil }
        isSwitching = true
        let next = Self.partName(name, index: parts.count)
        parts.append(next)
        return next
    }

    /// The next part is being written.
    public mutating func switchFinished() {
        isSwitching = false
    }

    /// The next part never started (a stop overtook the switch, or the stream refused it): it is no part at all.
    public mutating func switchFailed() {
        guard isSwitching else { return }
        isSwitching = false
        parts.removeLast()
    }

    public mutating func beginStop() {
        isStopping = true
    }

    public mutating func finished(part index: Int) -> Finish {
        guard parts.indices.contains(index), finishedParts.insert(index).inserted else { return .expected }
        let newest = index == parts.count - 1
        return newest && !isSwitching && !isStopping ? .endedEarly : .expected
    }

    /// The peek when the parts could not be joined: none is lost, they are in the tray side by side.
    public static func unjoinedPeek(parts: Int) -> (title: String, subtitle: String) {
        ("Saved in \(parts) parts", "They could not be joined")
    }

    /// The peek when a part did not play and was left out of the recording (audit, 2026-12-28).
    public static func lostPeek(lost: Int) -> (title: String, subtitle: String) {
        ("Part of the recording was lost", lost == 1 ? "One part could not be read" : "\(lost) parts could not be read")
    }

    private static func stem(_ name: String) -> String {
        (name as NSString).deletingPathExtension
    }
}

/// Where each part's tracks go in the joined recording (Mic button fix, 2026-12-28). Parts follow each other, each as
/// long as its longest track, so the moment of each switch is skipped and no sound is cut. Where a part has no pictures
/// (a still screen writes none), the last picture is held. Sound of one format shares a track across parts; a new format (the microphone next to system sound) gets its own,
/// so two sources never share one track. Silences are explicit empty ranges.
public enum RecordingJoin {
    public struct Audio: Equatable, Sendable {
        public var range: CMTimeRange
        /// Format, sample rate and channels, as the app reads them; equal strings may share a track.
        public var format: String

        public init(range: CMTimeRange, format: String) {
            self.range = range
            self.format = format
        }
    }

    public struct Part: Equatable, Sendable {
        /// nil when the part has no video track.
        public var video: CMTimeRange?
        public var audio: [Audio]

        public init(video: CMTimeRange?, audio: [Audio]) {
            self.video = video
            self.audio = audio
        }
    }

    public enum Track: Hashable, Sendable {
        case video
        case audio(Int)
    }

    public enum Step: Equatable, Sendable {
        /// Insert `range` of the part's track (`source`: 0 for video, else the index among its audio tracks) at `at`.
        case media(part: Int, source: Int, track: Track, range: CMTimeRange, at: CMTime)
        case empty(track: Track, range: CMTimeRange)
        /// Show `range` of the part's video (its last picture) again and again from `at` to `until`. Repeated, not
        /// stretched: a passthrough export refuses a stretched edit (measured in RecordingJoinerTests, 2026-12-28).
        case hold(part: Int, range: CMTimeRange, at: CMTime, until: CMTime)
    }

    public struct Plan: Equatable, Sendable {
        public var steps: [Step]
        public var audioTracks: Int
        public var duration: CMTime
    }

    /// How much of the last picture a hold stretches: one frame at the recording's 30 fps.
    static let heldFrame = CMTime(value: 1, timescale: 30)

    public static func plan(_ parts: [Part]) -> Plan {
        var steps: [Step] = []
        var formats: [String] = []
        var ends: [CMTime] = []
        var cursor = CMTime.zero
        /// Where the joined video's pictures end so far, and how much of the last one a hold may stretch.
        var videoEnd = CMTime.zero
        var lastFrame: (part: Int, range: CMTimeRange)?
        func fillPicture(until time: CMTime) {
            guard videoEnd < time else { return }
            if let lastFrame {
                steps.append(.hold(part: lastFrame.part, range: lastFrame.range, at: videoEnd, until: time))
            } else {
                steps.append(.empty(track: .video, range: CMTimeRange(start: videoEnd, end: time)))
            }
            videoEnd = time
        }
        for (index, part) in parts.enumerated() {
            guard let video = part.video, video.isUsable, video.duration > .zero else { continue }
            let sounds = part.audio.enumerated().filter { $0.element.range.isUsable && $0.element.range.duration > .zero }
            // A part lasts from its first track's start to its last track's end: a still screen writes no frames, so
            // the video alone would cut sound at both ends of a Mic switch (second audit, 2026-12-28).
            let span = sounds.reduce(video) { $0.union($1.element.range) }
            let videoAt = cursor + (video.start - span.start)
            fillPicture(until: videoAt)
            steps.append(.media(part: index, source: 0, track: .video, range: video, at: videoAt))
            videoEnd = videoAt + video.duration
            let held = min(Self.heldFrame, video.duration)
            lastFrame = (index, CMTimeRange(start: video.end - held, duration: held))
            var used: Set<Int> = []
            for (source, audio) in sounds {
                var cut = audio.range
                let slot: Int
                if let shared = formats.indices.first(where: { formats[$0] == audio.format && !used.contains($0) }) {
                    slot = shared
                } else {
                    formats.append(audio.format)
                    ends.append(.zero)
                    slot = formats.count - 1
                }
                used.insert(slot)
                var at = cursor + (cut.start - span.start)
                // Rounding between timescales can leave the last part's sound a tick long: never overlap it.
                if ends[slot] > at {
                    let overlap = ends[slot] - at
                    guard cut.duration > overlap else { continue }
                    cut = CMTimeRange(start: cut.start + overlap, duration: cut.duration - overlap)
                    at = ends[slot]
                }
                if ends[slot] < at {
                    steps.append(.empty(track: .audio(slot), range: CMTimeRange(start: ends[slot], end: at)))
                }
                steps.append(.media(part: index, source: source, track: .audio(slot), range: cut, at: at))
                ends[slot] = at + cut.duration
            }
            cursor = cursor + span.duration
        }
        fillPicture(until: cursor)
        return Plan(steps: steps, audioTracks: formats.count, duration: cursor)
    }
}

private extension CMTimeRange {
    /// A real range: start and length are numbers (not invalid, indefinite or infinite).
    var isUsable: Bool { isValid && start.isNumeric && duration.isNumeric }
}
