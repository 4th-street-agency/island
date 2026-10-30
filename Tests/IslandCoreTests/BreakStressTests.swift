import Foundation
import Testing
@testable import IslandCore

/// Fixes from the breaks stress test (2026-10-30).

/// Muting on a call can make the call app let go of the microphone; the call pause must hold through that.
@Suite struct CallHoldTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let island: Int32 = 100

    /// `update` is mutating, which `#expect` cannot call directly.
    func on(_ hold: inout CallHold, now: Date, processes: [AudioProcessInput], camera: Bool, excluding: Int32) -> Bool {
        hold.update(now: now, processes: processes, camera: camera, excluding: excluding)
    }

    func process(_ pid: Int32, input: Bool = false, output: Bool = false) -> AudioProcessInput {
        AudioProcessInput(pid: pid, isRunningInput: input, isRunningOutput: output)
    }

    @Test func nothingRecordingIsNoCall() {
        var hold = CallHold()
        #expect(!on(&hold, now: t0, processes: [process(200, output: true)], camera: false, excluding: island))
    }

    @Test func theMicrophoneOrTheCameraIsACall() {
        var hold = CallHold()
        #expect(on(&hold, now: t0, processes: [process(200, input: true)], camera: false, excluding: island))
        var camera = CallHold()
        #expect(on(&camera, now: t0, processes: [], camera: true, excluding: island))
    }

    @Test func islandRecordingNeverCounts() {
        var hold = CallHold()
        #expect(!on(&hold, now: t0, processes: [process(island, input: true, output: true)], camera: false,
                     excluding: island))
        #expect(!on(&hold, now: t0 + 1, processes: [], camera: false, excluding: island))
    }

    @Test func theCallHoldsWhileTheAppThatRecordedStillPlaysAudio() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [process(200, input: true, output: true)], camera: false, excluding: island)
        #expect(hold.recorder == 200)
        // Muted: the app let go of the microphone but the call still plays. Long past the 3 minutes.
        #expect(on(&hold, now: t0 + 600, processes: [process(200, output: true)], camera: false, excluding: island))
    }

    @Test func anotherAppPlayingDoesNotHoldTheCall() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [process(200, input: true)], camera: false, excluding: island)
        #expect(!on(&hold, now: t0 + 200, processes: [process(300, output: true)], camera: false, excluding: island))
    }

    @Test func theCallHoldsThreeMinutesAfterTheLastSignal() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [process(200, input: true)], camera: false, excluding: island)
        #expect(on(&hold, now: t0 + 179, processes: [], camera: false, excluding: island))
        #expect(!on(&hold, now: t0 + 180, processes: [], camera: false, excluding: island))
    }

    @Test func theCameraAlsoStartsTheThreeMinutes() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [], camera: true, excluding: island)
        #expect(on(&hold, now: t0 + 120, processes: [], camera: false, excluding: island))
        #expect(!on(&hold, now: t0 + 181, processes: [], camera: false, excluding: island))
    }

    @Test func onceTheRecorderStopsPlayingItIsForgotten() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [process(200, input: true, output: true)], camera: false, excluding: island)
        // The call ended: no output. The three minutes still run.
        #expect(on(&hold, now: t0 + 10, processes: [], camera: false, excluding: island))
        #expect(hold.recorder == nil)
        // Later music from the same app is not a call.
        #expect(!on(&hold, now: t0 + 400, processes: [process(200, output: true)], camera: false, excluding: island))
    }

    @Test func answeringACallStartsTheThreeMinutes() {
        var hold = CallHold()
        hold.answered(now: t0)
        #expect(on(&hold, now: t0 + 60, processes: [], camera: false, excluding: island))
        #expect(!on(&hold, now: t0 + 180, processes: [], camera: false, excluding: island))
    }
}

/// Music a break paused comes back only to someone who is there, on the same output (stress test 2026-10-30).
@Suite struct BreakMusicResumeTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let airPods: UInt32 = 7
    let speakers: UInt32 = 42

    func paused() -> BreakMediaPause {
        var media = BreakMediaPause()
        _ = media.breakStarted(isPlaying: true, enabled: true, device: airPods)
        return media
    }

    @Test func theOutputIsRememberedWhenPausing() {
        #expect(paused().device == airPods)
    }

    @Test func noInputForFiveSecondsHoldsTheResumeUntilInputComes() {
        var media = paused()
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 5, device: airPods) == nil)
        #expect(media.resumeBy == t0 + 300)
        // Still away.
        #expect(media.tick(now: t0 + 60, secondsSinceInput: 65, device: airPods) == nil)
        // Back: the first input after the break ended plays it.
        #expect(media.tick(now: t0 + 61, secondsSinceInput: 0.5, device: airPods) == .play)
        #expect(media.resumeBy == nil)
        #expect(media.tick(now: t0 + 62, secondsSinceInput: 0, device: airPods) == nil)
    }

    @Test func aDifferentOutputHoldsTheResume() {
        var media = paused()
        // The AirPods went back in their case: the Mac's speakers are the output now.
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers) == nil)
        #expect(media.tick(now: t0 + 2, secondsSinceInput: 0, device: speakers) == nil)
        // They come back within the 5 minutes, and the next input plays.
        #expect(media.tick(now: t0 + 100, secondsSinceInput: 0, device: airPods) == .play)
    }

    @Test func theHeldResumeIsDroppedAfterFiveMinutes() {
        var media = paused()
        _ = media.breakEnded(onCall: false, now: t0, secondsSinceInput: 30, device: airPods)
        #expect(media.tick(now: t0 + 300, secondsSinceInput: 0, device: airPods) == nil)
        #expect(media.resumeBy == nil)
        #expect(media.tick(now: t0 + 301, secondsSinceInput: 0, device: airPods) == nil)
    }

    @Test func inputFromBeforeTheBreakEndedDoesNotCount() {
        var media = paused()
        _ = media.breakEnded(onCall: false, now: t0, secondsSinceInput: 10, device: airPods)
        #expect(media.tick(now: t0 + 1, secondsSinceInput: 11, device: airPods) == nil)
    }

    @Test func aNewBreakDropsAHeldResume() {
        var media = paused()
        _ = media.breakEnded(onCall: false, now: t0, secondsSinceInput: 30, device: airPods)
        #expect(media.breakStarted(isPlaying: false, enabled: true, device: airPods) == nil)
        #expect(media.resumeBy == nil)
        #expect(media.tick(now: t0 + 2, secondsSinceInput: 0, device: airPods) == nil)
    }
}
