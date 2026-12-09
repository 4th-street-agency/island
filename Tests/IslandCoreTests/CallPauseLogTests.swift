import Foundation
import Testing
@testable import IslandCore

/// Why breaks paused for a call, written down (Isaac 2026-12-09: "Why does island think I'm on a call right now? ...
/// check logs", and Island had no log to check). One line when the pause starts, one when its cause changes, one when
/// it ends. Never a calendar event's title.
@Suite struct CallPauseLogTests {
    let t0 = Date(timeIntervalSince1970: 1_796_850_000)
    let utc = TimeZone(identifier: "UTC")!

    func update(_ log: inout CallPauseLog, _ cause: CallPauseCause?, at seconds: TimeInterval) -> [String] {
        log.update(cause: cause, now: t0 + seconds, timeZone: utc)
    }

    @Test func nothingIsWrittenWhileThereIsNoCall() {
        var log = CallPauseLog()
        #expect(update(&log, nil, at: 0).isEmpty)
        #expect(update(&log, nil, at: 1).isEmpty)
    }

    @Test func theStartSaysWhatLookedLikeACall() {
        var log = CallPauseLog()
        #expect(update(&log, .microphone(app: "Zoom"), at: 0)
                == ["2026-12-09 21:00:00  Breaks paused for a call: Zoom has used the microphone for 15 seconds."])
        // The same cause on later ticks writes nothing more.
        #expect(update(&log, .microphone(app: "Zoom"), at: 1).isEmpty)
    }

    @Test func aChangedCauseIsWritten() {
        var log = CallPauseLog()
        _ = update(&log, .microphone(app: "Zoom"), at: 0)
        #expect(update(&log, .stillPlaying(app: "Zoom"), at: 60)
                == ["2026-12-09 21:01:00  Still paused: Zoom stopped recording but is still playing audio."])
    }

    @Test func theEndSaysHowLongItLasted() {
        var log = CallPauseLog()
        _ = update(&log, .camera, at: 0)
        _ = update(&log, .holdAfterCamera, at: 30)
        #expect(update(&log, nil, at: 30 + 180)
                == ["2026-12-09 21:03:30  Call pause ended after 3 min 30 s."])
        #expect(update(&log, nil, at: 300).isEmpty)
    }

    @Test func everyCauseReadsAsASentence() {
        let causes: [CallPauseCause] = [.microphone(app: "Zoom"), .stillPlaying(app: "Zoom"), .camera,
                                        .holdAfterMicrophone, .holdAfterCamera, .holdAfterAnswer, .calendar, .test]
        for cause in causes {
            #expect(cause.text.hasSuffix("."))
            #expect(!cause.text.isEmpty)
        }
        #expect(CallPauseCause.calendar.text
                == "a calendar meeting with a join link and other people in it is under way.")
    }

    @Test func durationsReadInHoursMinutesAndSeconds() {
        #expect(CallPauseLog.duration(42) == "42 s")
        #expect(CallPauseLog.duration(180) == "3 min")
        #expect(CallPauseLog.duration(3 * 3600 + 5 * 60 + 9) == "3 h 5 min")
    }
}

/// `CallHold` says why it holds, so the pause log can say it too.
@Suite struct CallHoldReasonTests {
    let t0 = Date(timeIntervalSince1970: 1_790_000_000)
    let island: Int32 = 100

    func process(_ pid: Int32, input: Bool = false, output: Bool = false) -> AudioProcessInput {
        AudioProcessInput(pid: pid, isRunningInput: input, isRunningOutput: output)
    }

    func record(_ hold: inout CallHold, _ pid: Int32, from start: Date, seconds: Int = 15, output: Bool = false) {
        for s in 0...seconds {
            _ = hold.update(now: start + TimeInterval(s), processes: [process(pid, input: true, output: output)],
                            camera: false, excluding: island)
        }
    }

    @Test func recordingThenStillPlayingThenTheHold() {
        var hold = CallHold()
        record(&hold, 200, from: t0, output: true)
        #expect(hold.reason == .recording)
        _ = hold.update(now: t0 + 20, processes: [process(200, output: true)], camera: false, excluding: island)
        #expect(hold.reason == .recorderPlaying)
        _ = hold.update(now: t0 + 30, processes: [], camera: false, excluding: island)
        #expect(hold.reason == .afterMicrophone)
        _ = hold.update(now: t0 + 400, processes: [], camera: false, excluding: island)
        #expect(hold.reason == nil)
    }

    @Test func theCameraAndAnsweringHaveTheirOwnReasons() {
        var camera = CallHold()
        _ = camera.update(now: t0, processes: [], camera: true, excluding: island)
        #expect(camera.reason == .camera)
        _ = camera.update(now: t0 + 10, processes: [], camera: false, excluding: island)
        #expect(camera.reason == .afterCamera)
        var answered = CallHold()
        answered.answered(now: t0)
        _ = answered.update(now: t0 + 10, processes: [], camera: false, excluding: island)
        #expect(answered.reason == .afterAnswer)
    }

    @Test func noCallIsNoReason() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [process(300, input: true)], camera: false, excluding: island)
        #expect(hold.reason == nil)
    }
}

/// The log file stays small: past `maxBytes`, the oldest lines go.
@Suite struct CallPauseLogFileTests {
    func tempFile() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("call-pause-\(UUID().uuidString)/call-pause.log")
    }

    @Test func linesAreAppendedAndTheFolderIsMade() throws {
        let url = tempFile()
        CallPauseLog.append(["one", "two"], to: url)
        CallPauseLog.append(["three"], to: url)
        #expect(try String(contentsOf: url, encoding: .utf8) == "one\ntwo\nthree\n")
    }

    @Test func pastTheLimitTheOldestLinesGo() throws {
        let url = tempFile()
        let lines = (0..<100).map { String(format: "line %03d xxxxxxxxxxxxxxxxxxxx", $0) }
        CallPauseLog.append(lines, to: url, maxBytes: 1000)
        let kept = try String(contentsOf: url, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(kept.last == "line 099 xxxxxxxxxxxxxxxxxxxx")
        #expect(kept.count < 100)
        #expect(try Data(contentsOf: url).count <= 1000)
        #expect(kept.first.map { $0.hasPrefix("line ") } == true)
    }
}
