import CoreMedia
import Foundation
import Testing
@testable import IslandCore

/// The Mic button keeps the whole recording (2026-12-28 spec): a recording in parts, and how they are joined.
@Suite struct RecordingTakeTests {
    let name = "Island Recording 2026-12-28 at 14.05.00.mp4"

    @Test func partsAreNamedAfterTheRecording() {
        #expect(RecordingTake.partName(name, index: 0) == name)
        #expect(RecordingTake.partName(name, index: 1) == "Island Recording 2026-12-28 at 14.05.00 part 2.mp4")
        #expect(RecordingTake.partName(name, index: 2) == "Island Recording 2026-12-28 at 14.05.00 part 3.mp4")
        // The join in progress is never taken for a recording: a crash there leaves the parts, recovered once.
        let joining = RecordingTake(name: name).joinedName
        #expect(joining == "Joining Island Recording 2026-12-28 at 14.05.00.mp4")
        #expect(!RecordingRecovery.isCandidate(name: joining, modified: .distantPast, now: Date()))
        // The launch sweep recovers parts a crash left behind.
        #expect(RecordingRecovery.isCandidate(name: RecordingTake.partName(name, index: 1), modified: .distantPast, now: Date()))
    }

    @Test func aRecordingWithNoSwitchIsOneFileAsBefore() {
        var take = RecordingTake(name: name)
        #expect(take.parts == [name])
        #expect(!take.needsJoin)
        take.beginStop()
        #expect(take.finished(part: 0) == .expected)
        #expect(take.allFinished)
    }

    @Test func aSwitchClosesThePartOnPurposeAndOpensTheNext() {
        var take = RecordingTake(name: name)
        #expect(take.beginSwitch() == "Island Recording 2026-12-28 at 14.05.00 part 2.mp4")
        #expect(take.isSwitching)
        // The old part finishes because it was removed: expected, during the switch or after it.
        #expect(take.finished(part: 0) == .expected)
        take.switchFinished()
        #expect(!take.isSwitching)
        #expect(take.parts.count == 2)
        #expect(take.needsJoin)
        #expect(!take.allFinished)
    }

    @Test func theNewestPartFinishingByItselfEndedEarly() {
        var take = RecordingTake(name: name)
        #expect(take.finished(part: 0) == .endedEarly)
        var switched = RecordingTake(name: name)
        _ = switched.beginSwitch()
        switched.switchFinished()
        #expect(switched.finished(part: 1) == .endedEarly)
        #expect(switched.finished(part: 0) == .expected)
    }

    @Test func anyFinishDuringAStopIsExpected() {
        var take = RecordingTake(name: name)
        _ = take.beginSwitch()
        take.switchFinished()
        take.beginStop()
        #expect(take.finished(part: 1) == .expected)
        #expect(!take.allFinished)
        #expect(take.finished(part: 0) == .expected)
        #expect(take.allFinished)
    }

    @Test func aFinishIsCountedOnceAndOutOfRangeIsIgnored() {
        var take = RecordingTake(name: name)
        #expect(take.finished(part: 0) == .endedEarly)
        #expect(take.finished(part: 0) == .expected)
        #expect(take.finished(part: 7) == .expected)
        #expect(take.finished(part: -1) == .expected)
        #expect(take.allFinished)
    }

    @Test func aFailedSwitchDropsTheUnstartedPart() {
        var take = RecordingTake(name: name)
        _ = take.beginSwitch()
        _ = take.finished(part: 0)
        take.switchFailed()
        #expect(take.parts == [name])
        #expect(!take.isSwitching)
        // Nothing is being written any more: the recording has to end.
        #expect(take.allFinished)
    }

    @Test func noSwitchStartsDuringAStopOrAnotherSwitch() {
        var take = RecordingTake(name: name)
        _ = take.beginSwitch()
        #expect(take.beginSwitch() == nil)
        take.switchFinished()
        take.beginStop()
        #expect(take.beginSwitch() == nil)
        #expect(take.parts.count == 2)
    }
}

@Suite struct RecordingJoinTests {
    func t(_ seconds: Double) -> CMTime { CMTime(seconds: seconds, preferredTimescale: 600) }
    func r(_ start: Double, _ duration: Double) -> CMTimeRange { CMTimeRange(start: t(start), duration: t(duration)) }

    @Test func partsFollowEachOtherOnTheVideoTimeline() {
        let plan = RecordingJoin.plan([
            .init(video: r(0, 3), audio: []),
            .init(video: r(0, 2), audio: []),
            .init(video: r(0, 4), audio: []),
        ])
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0, 3), at: t(0)),
            .media(part: 1, source: 0, track: .video, range: r(0, 2), at: t(3)),
            .media(part: 2, source: 0, track: .video, range: r(0, 4), at: t(5)),
        ])
        #expect(plan.audioTracks == 0)
        #expect(plan.duration == t(9))
    }

    @Test func aVideoThatStartsLateIsTakenFromItsOwnStart() {
        let plan = RecordingJoin.plan([.init(video: r(0.5, 2), audio: []), .init(video: r(0.2, 1), audio: [])])
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0.5, 2), at: t(0)),
            .media(part: 1, source: 0, track: .video, range: r(0.2, 1), at: t(2)),
        ])
    }

    /// A still screen writes no frames, so a part's video can be shorter than its sound (second audit, 2026-12-28):
    /// nothing the microphone heard is cut, and the last picture is held over the stretch without frames.
    @Test func soundLongerThanTheVideoIsKeptAndThePictureHeld() {
        let frame = CMTime(value: 1, timescale: 30)
        let plan = RecordingJoin.plan([
            .init(video: r(0, 3), audio: [.init(range: r(0.1, 3.5), format: "aac-48000-2")]),
            .init(video: r(0.2, 2), audio: [.init(range: r(0, 2.1), format: "aac-48000-2")]),
        ])
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0, 3), at: t(0)),
            .empty(track: .audio(0), range: r(0, 0.1)),
            .media(part: 0, source: 0, track: .audio(0), range: r(0.1, 3.5), at: t(0.1)),
            .hold(part: 0, range: CMTimeRange(start: t(3) - frame, duration: frame), at: t(3), until: t(3.8)),
            .media(part: 1, source: 0, track: .video, range: r(0.2, 2), at: t(3.8)),
            .media(part: 1, source: 0, track: .audio(0), range: r(0, 2.1), at: t(3.6)),
        ])
        #expect(plan.audioTracks == 1)
        #expect(plan.duration == t(5.8))
    }

    @Test func talkAfterAPressOnAStillScreenIsKept() {
        // The screen only changes 1.5 s into part 2, and the talking starts at once.
        let frame = CMTime(value: 1, timescale: 30)
        let plan = RecordingJoin.plan([
            .init(video: r(0, 2), audio: []),
            .init(video: r(1.5, 0.5), audio: [.init(range: r(0, 2), format: "mic")]),
        ])
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0, 2), at: t(0)),
            .hold(part: 0, range: CMTimeRange(start: t(2) - frame, duration: frame), at: t(2), until: t(3.5)),
            .media(part: 1, source: 0, track: .video, range: r(1.5, 0.5), at: t(3.5)),
            .empty(track: .audio(0), range: r(0, 2)),
            .media(part: 1, source: 0, track: .audio(0), range: r(0, 2), at: t(2)),
        ])
        #expect(plan.duration == t(4))
    }

    @Test func aShortVideoHoldsOnlyWhatItHas() {
        // A video shorter than one frame is held from its start; a picture ending early is held to the end.
        let plan = RecordingJoin.plan([.init(video: r(0, 0.01), audio: [.init(range: r(0, 1), format: "a")])])
        #expect(plan.steps.last == .hold(part: 0, range: r(0, 0.01), at: t(0.01), until: t(1)))
    }

    @Test func theMicrophoneGetsItsOwnTrackWithSilenceWhereItWasOff() {
        let system = "aac-48000-2", mic = "aac-48000-1"
        let plan = RecordingJoin.plan([
            .init(video: r(0, 2), audio: [.init(range: r(0, 2), format: system)]),
            .init(video: r(0, 3), audio: [.init(range: r(0, 3), format: mic), .init(range: r(0, 3), format: system)]),
            .init(video: r(0, 1), audio: [.init(range: r(0, 1), format: system)]),
        ])
        #expect(plan.audioTracks == 2)
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0, 2), at: t(0)),
            .media(part: 0, source: 0, track: .audio(0), range: r(0, 2), at: t(0)),
            .media(part: 1, source: 0, track: .video, range: r(0, 3), at: t(2)),
            .empty(track: .audio(1), range: r(0, 2)),
            .media(part: 1, source: 0, track: .audio(1), range: r(0, 3), at: t(2)),
            .media(part: 1, source: 1, track: .audio(0), range: r(0, 3), at: t(2)),
            .media(part: 2, source: 0, track: .video, range: r(0, 1), at: t(5)),
            .media(part: 2, source: 0, track: .audio(0), range: r(0, 1), at: t(5)),
        ])
    }

    @Test func twoTracksOfOneFormatInAPartGetTwoTracks() {
        let plan = RecordingJoin.plan([
            .init(video: r(0, 1), audio: [.init(range: r(0, 1), format: "a"), .init(range: r(0, 1), format: "a")]),
        ])
        #expect(plan.audioTracks == 2)
    }

    @Test func silenceFillsAPartWithoutSound() {
        let plan = RecordingJoin.plan([
            .init(video: r(0, 2), audio: [.init(range: r(0, 2), format: "a")]),
            .init(video: r(0, 2), audio: []),
            .init(video: r(0, 1), audio: [.init(range: r(0, 1), format: "a")]),
        ])
        #expect(plan.steps.contains(.empty(track: .audio(0), range: r(2, 2))))
        #expect(plan.steps.last == .media(part: 2, source: 0, track: .audio(0), range: r(0, 1), at: t(4)))
    }

    @Test func roundingNeverLetsSoundOverlapTheNextPart() {
        // A tick past the part's end, as mixed timescales can round.
        let tick = CMTime(value: 1, timescale: 48_000)
        let plan = RecordingJoin.plan([
            .init(video: r(0, 2), audio: [.init(range: CMTimeRange(start: .zero, duration: t(2) + tick), format: "a")]),
            .init(video: r(0, 1), audio: [.init(range: r(0, 1), format: "a")]),
        ])
        var ends: CMTime = .zero
        for case let .media(_, _, .audio(0), range, at) in plan.steps {
            #expect(at >= ends)
            ends = at + range.duration
        }
        #expect(ends <= plan.duration)
    }

    @Test func timesThatAreNotNumbersAreSkipped() {
        let plan = RecordingJoin.plan([
            .init(video: CMTimeRange(start: .zero, duration: .indefinite), audio: []),
            .init(video: CMTimeRange(start: .invalid, duration: t(1)), audio: []),
            .init(video: r(0, 1), audio: [.init(range: CMTimeRange(start: .zero, duration: .indefinite), format: "a")]),
        ])
        #expect(plan.steps == [.media(part: 2, source: 0, track: .video, range: r(0, 1), at: t(0))])
        #expect(plan.duration == t(1))
    }

    @Test func soundFarFromThePicturesIsKeptAndThePictureHeldUntilItEnds() {
        let frame = CMTime(value: 1, timescale: 30)
        let plan = RecordingJoin.plan([.init(video: r(0, 2), audio: [.init(range: r(5, 1), format: "a")])])
        #expect(plan.steps == [
            .media(part: 0, source: 0, track: .video, range: r(0, 2), at: t(0)),
            .empty(track: .audio(0), range: r(0, 5)),
            .media(part: 0, source: 0, track: .audio(0), range: r(5, 1), at: t(5)),
            .hold(part: 0, range: CMTimeRange(start: t(2) - frame, duration: frame), at: t(2), until: t(6)),
        ])
        #expect(plan.duration == t(6))
    }

    @Test func aPartWithNoVideoOrNoLengthIsSkipped() {
        let plan = RecordingJoin.plan([
            .init(video: nil, audio: [.init(range: r(0, 2), format: "a")]),
            .init(video: r(0, 0), audio: []),
            .init(video: r(0, 2), audio: []),
        ])
        #expect(plan.steps == [.media(part: 2, source: 0, track: .video, range: r(0, 2), at: t(0))])
        #expect(plan.audioTracks == 0)
        #expect(plan.duration == t(2))
    }
}

@Suite struct RecordingEndedEarlyTests {
    @Test func aFileThatEndedByItselfSaysSo() {
        let early = [RecordingError.endedEarly]
        #expect(RecordingStopReason.classify(errors: early, displayPresent: true, stoppedBySystem: false) == .endedEarly)
        // A reason that came with it wins.
        #expect(RecordingStopReason.classify(errors: early, displayPresent: false, stoppedBySystem: false) == .displayDisconnected)
        #expect(RecordingStopReason.classify(errors: early, displayPresent: true, stoppedBySystem: true) == .stoppedByMacOS)
        let full = early + [RecordingError(domain: "NSPOSIXErrorDomain", code: 28)]
        #expect(RecordingStopReason.classify(errors: full, displayPresent: true, stoppedBySystem: false) == .diskFull)
    }

    @Test func itsPeekNamesWhatHappened() {
        #expect(RecordingStopReason.endedEarly.needsPeek(kept: true))
        #expect(RecordingStopReason.endedEarly.peek(kept: true) == ("Recording ended early", "Kept what was recorded"))
        #expect(RecordingStopReason.endedEarly.peek(kept: false) == ("Recording ended early", "Nothing could be kept"))
    }

    @Test func partsThatCouldNotBeJoinedSaySo() {
        #expect(RecordingTake.unjoinedPeek(parts: 3) == ("Saved in 3 parts", "They could not be joined"))
        #expect(RecordingTake.lostPeek(lost: 1) == ("Part of the recording was lost", "One part could not be read"))
        #expect(RecordingTake.lostPeek(lost: 2).subtitle == "2 parts could not be read")
        for text in [RecordingTake.unjoinedPeek(parts: 2).title, RecordingStopReason.endedEarly.peek(kept: true).title,
                     RecordingTake.lostPeek(lost: 2).title] {
            #expect(!text.contains("\u{2014}") && !text.contains("\u{2013}"))
        }
    }
}
