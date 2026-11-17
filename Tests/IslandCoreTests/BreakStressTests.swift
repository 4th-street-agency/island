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

    /// `pid` records once a second from `start` for `seconds` (inclusive), also playing when `output`. The last answer.
    @discardableResult
    func record(_ hold: inout CallHold, _ pid: Int32, from start: Date, seconds: Int = 15, output: Bool = false) -> Bool {
        var on = false
        for s in 0...seconds {
            on = hold.update(now: start + TimeInterval(s), processes: [process(pid, input: true, output: output)],
                             camera: false, excluding: island)
        }
        return on
    }

    @Test func nothingRecordingIsNoCall() {
        var hold = CallHold()
        #expect(!on(&hold, now: t0, processes: [process(200, output: true)], camera: false, excluding: island))
    }

    @Test func fifteenSecondsOfRecordingOrTheCameraIsACall() {
        var hold = CallHold()
        #expect(!record(&hold, 200, from: t0, seconds: 14))
        #expect(on(&hold, now: t0 + 15, processes: [process(200, input: true)], camera: false, excluding: island))
        var camera = CallHold()
        #expect(on(&camera, now: t0, processes: [], camera: true, excluding: island))
    }

    /// Measured 2026-11-17: macOS's MediaRemoteUIService opens the microphone for 1 to 6 s every minute or two, with
    /// no mic indicator; counted as a call, its 3 minute hold never ran out and breaks stayed "Paused · call".
    @Test func shortBurstsOfRecordingAreNoCall() {
        var hold = CallHold()
        for burst in 0..<10 {
            let start = t0 + TimeInterval(burst * 90)
            #expect(!record(&hold, 300, from: start, seconds: 6))
            #expect(!on(&hold, now: start + 30, processes: [], camera: false, excluding: island))
        }
    }

    @Test func aGapOfAFewSecondsKeepsTheRecordingRun() {
        var hold = CallHold()
        record(&hold, 200, from: t0, seconds: 8)
        // Missed a tick at t0 + 9 and t0 + 10.
        #expect(record(&hold, 200, from: t0 + 11, seconds: 4))
        var broken = CallHold()
        record(&broken, 200, from: t0, seconds: 8)
        // Four seconds without input start the run again.
        #expect(!record(&broken, 200, from: t0 + 13, seconds: 10))
    }

    @Test func islandRecordingNeverCounts() {
        var hold = CallHold()
        for s in 0...30 {
            #expect(!on(&hold, now: t0 + TimeInterval(s), processes: [process(island, input: true, output: true)],
                         camera: false, excluding: island))
        }
    }

    @Test func theCallHoldsWhileTheAppThatRecordedStillPlaysAudio() {
        var hold = CallHold()
        record(&hold, 200, from: t0, output: true)
        #expect(hold.recorder == 200)
        // Muted: the app let go of the microphone but the call still plays. Long past the 3 minutes.
        #expect(on(&hold, now: t0 + 600, processes: [process(200, output: true)], camera: false, excluding: island))
    }

    @Test func aShortRecorderPlayingDoesNotHoldACall() {
        var hold = CallHold()
        record(&hold, 300, from: t0, seconds: 5, output: true)
        #expect(hold.recorder == nil)
        #expect(!on(&hold, now: t0 + 6, processes: [process(300, output: true)], camera: false, excluding: island))
    }

    @Test func anotherAppPlayingDoesNotHoldTheCall() {
        var hold = CallHold()
        record(&hold, 200, from: t0)
        #expect(!on(&hold, now: t0 + 215, processes: [process(300, output: true)], camera: false, excluding: island))
    }

    @Test func theCallHoldsThreeMinutesAfterTheLastSignal() {
        var hold = CallHold()
        record(&hold, 200, from: t0)
        #expect(on(&hold, now: t0 + 15 + 179, processes: [], camera: false, excluding: island))
        #expect(!on(&hold, now: t0 + 15 + 180, processes: [], camera: false, excluding: island))
    }

    @Test func theCameraAlsoStartsTheThreeMinutes() {
        var hold = CallHold()
        _ = hold.update(now: t0, processes: [], camera: true, excluding: island)
        #expect(on(&hold, now: t0 + 120, processes: [], camera: false, excluding: island))
        #expect(!on(&hold, now: t0 + 181, processes: [], camera: false, excluding: island))
    }

    @Test func onceTheRecorderStopsPlayingItIsForgotten() {
        var hold = CallHold()
        record(&hold, 200, from: t0, output: true)
        // The call ended: no output. The three minutes still run.
        #expect(on(&hold, now: t0 + 25, processes: [], camera: false, excluding: island))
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

/// A smart pause keeps the island countdown, dimmed, saying why; a full screen pause stops after an hour.
@Suite struct BreakPauseReasonTests {
    static let t0 = Date(timeIntervalSince1970: 1_000_000)

    func scheduler() -> BreakScheduler {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return BreakScheduler(now: Self.t0, calendar: calendar)
    }

    func tick(_ scheduler: inout BreakScheduler, at now: Date, paused: BreakPauseReason) {
        _ = scheduler.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000, pausedReason: paused))
    }

    @Test(arguments: [BreakPauseReason.meeting, .fullScreen, .recording])
    func aSmartPauseKeepsTheIslandCountdown(reason: BreakPauseReason) {
        var breaks = scheduler()
        tick(&breaks, at: Self.t0 + 1, paused: reason)
        #expect(breaks.phase == .paused(reason))
        #expect(breaks.showsLiveCountdown)
    }

    @Test func aManualPauseStillHidesIt() {
        var breaks = scheduler()
        breaks.pause(until: Self.t0 + 600, now: Self.t0)
        tick(&breaks, at: Self.t0 + 1, paused: .none)
        #expect(!breaks.showsLiveCountdown)
    }

    @Test func theIslandSaysWhy() {
        #expect(BreakText.livePaused(.paused(.meeting), app: "Zoom") == "Paused · Zoom")
        #expect(BreakText.livePaused(.paused(.meeting), app: nil) == "Paused · call")
        #expect(BreakText.livePaused(.paused(.fullScreen), app: "Zoom") == "Paused · full screen")
        #expect(BreakText.livePaused(.paused(.recording), app: nil) == "Paused · recording")
        #expect(BreakText.livePaused(.paused(.idle), app: nil) == nil)
        #expect(BreakText.livePaused(.paused(.manual(until: Self.t0)), app: nil) == nil)
        #expect(BreakText.livePaused(.focusing, app: "Zoom") == nil)
    }

    @Test func theBreaksPageNamesTheAppOnTheCall() {
        #expect(BreakText.title(for: .paused(.meeting), now: Self.t0, callApp: "Zoom") == "Paused: Zoom call")
        #expect(BreakText.title(for: .paused(.meeting), now: Self.t0, callApp: nil) == "Paused: in a meeting")
        #expect(BreakText.title(for: .paused(.fullScreen), now: Self.t0, callApp: "Zoom") == "Paused: full screen app")
    }

    @Test func aFullScreenPauseEndsAfterAnHour() {
        var breaks = scheduler()
        var now = Self.t0
        // The hour runs from the first full screen tick.
        for _ in 0..<3600 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        #expect(breaks.phase == .paused(.fullScreen))
        #expect(breaks.focusSeconds == 0)
        now += 1
        tick(&breaks, at: now, paused: .fullScreen)
        #expect(breaks.phase == .focusing)
        // Breaks count again while the full screen app stays in front.
        for _ in 0..<120 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        #expect(breaks.focusSeconds >= 119)
    }

    @Test func leavingFullScreenForMoreThanAMinuteStartsTheHourOver() {
        var breaks = scheduler()
        var now = Self.t0
        for _ in 0..<3000 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        for _ in 0..<61 {
            now += 1
            tick(&breaks, at: now, paused: .none)
        }
        for _ in 0..<3000 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        #expect(breaks.phase == .paused(.fullScreen))
    }

    @Test func aMomentOutOfFullScreenDoesNotStartTheHourOver() {
        var breaks = scheduler()
        var now = Self.t0
        for _ in 0..<3000 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        for _ in 0..<5 {
            now += 1
            tick(&breaks, at: now, paused: .none)
        }
        for _ in 0..<601 {
            now += 1
            tick(&breaks, at: now, paused: .fullScreen)
        }
        #expect(breaks.phase == .focusing)
    }

    @Test func callsAndRecordingsAreNeverCapped() {
        var breaks = scheduler()
        var now = Self.t0
        for _ in 0..<4000 {
            now += 1
            tick(&breaks, at: now, paused: .meeting)
        }
        #expect(breaks.phase == .paused(.meeting))
    }
}

/// Isaac 2026-10-30: ten minutes with no input is time away even with the screen on (Keep awake, display sleep
/// Never). It resets focus the way time away does.
@Suite struct BreakIdleAwayTests {
    static let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// Focus for `focus` seconds, then no input for `idle` seconds; the events of the idle part.
    func run(focus: Int, idle: Int, settings: BreakSettings = BreakSettings()) -> (BreakScheduler, [BreakEvent]) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var breaks = BreakScheduler(settings: settings, now: Self.t0, calendar: calendar)
        var now = Self.t0
        for _ in 0..<focus {
            now += 1
            _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        }
        let away = now
        var events: [BreakEvent] = []
        for _ in 0..<idle {
            now += 1
            events += breaks.tick(now: now, input: BreakInput(secondsSinceInput: now.timeIntervalSince(away),
                                                              secondsSinceTyping: 1_000))
        }
        return (breaks, events)
    }

    @Test func idleAwayDefaultsToTenMinutes() {
        #expect(BreakSettings().idleAway == 600)
    }

    @Test func nineMinutesIdleStillHoldsFocus() {
        let (breaks, _) = run(focus: 300, idle: 599)
        #expect(breaks.focusSeconds == 419)
        #expect(breaks.breakNumber == 1)
    }

    @Test func tenMinutesIdleAfterLittleFocusStartsFocusOver() {
        let (breaks, _) = run(focus: 300, idle: 600)
        #expect(breaks.focusSeconds == 0)
        #expect(breaks.breakNumber == 1)
    }

    @Test func tenMinutesIdleAfterHalfTheIntervalIsANaturalBreak() {
        let (breaks, events) = run(focus: 700, idle: 600)
        #expect(breaks.focusSeconds == 0)
        #expect(breaks.breakNumber == 2)
        #expect(breaks.lastBreakAt == Self.t0 + 1300)
        // Still idle paused, and the idle notification came once.
        #expect(breaks.isIdlePaused)
        #expect(events == [.pausedForIdle])
    }

    @Test func stayingIdleCountsOnlyOneBreak() {
        let (breaks, events) = run(focus: 700, idle: 3 * 3600)
        #expect(breaks.breakNumber == 2)
        #expect(events == [.pausedForIdle])
    }

    @Test func comingBackCountsAfresh() {
        var (breaks, _) = run(focus: 700, idle: 700)
        let now = Self.t0 + 1400
        _ = breaks.tick(now: now + 1, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        _ = breaks.tick(now: now + 2, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        #expect(breaks.phase == .focusing)
        #expect(breaks.focusSeconds == 2)
    }

    @Test func aLongerAwayThresholdWins() {
        var settings = BreakSettings()
        settings.awayThreshold = 15 * 60
        let (breaks, _) = run(focus: 300, idle: 600, settings: settings)
        #expect(breaks.focusSeconds == 419)
    }

    @Test func quietThroughACallIsNotAway() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var breaks = BreakScheduler(now: Self.t0, calendar: calendar)
        var now = Self.t0
        for _ in 0..<300 {
            now += 1
            _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        }
        let away = now
        for _ in 0..<900 {
            now += 1
            _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: now.timeIntervalSince(away),
                                                        secondsSinceTyping: 1_000, pausedReason: .meeting))
        }
        #expect(breaks.focusSeconds == 300)
    }
}

/// "Until tomorrow" ran to midnight, so after midnight it paused a whole day. It now runs to 5:00.
@Suite struct PauseUntilMorningTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        utc.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    @Test func eveningPausesUntilFiveTheNextMorning() {
        #expect(BreakScheduler.morningAfter(at(30, 23, 30), calendar: utc) == at(31, 5))
        #expect(BreakScheduler.morningAfter(at(30, 9), calendar: utc) == at(31, 5))
    }

    @Test func afterMidnightPausesUntilFiveToday() {
        #expect(BreakScheduler.morningAfter(at(31, 0, 30), calendar: utc) == at(31, 5))
        #expect(BreakScheduler.morningAfter(at(31, 4, 59), calendar: utc) == at(31, 5))
        #expect(BreakScheduler.morningAfter(at(31, 5), calendar: utc) == at(31, 5).addingTimeInterval(86_400))
    }

    @Test func theTitleSaysUntilFive() {
        let now = at(31, 1)
        #expect(BreakText.title(for: .paused(.manual(until: at(31, 5))), now: now, calendar: utc) == "Paused until 5:00")
        // Any other time reads as what is left.
        #expect(BreakText.title(for: .paused(.manual(until: at(31, 4))), now: now, calendar: utc) == "Paused for 3 h")
    }
}

/// +1m, +5m and +15m on the Breaks page while focusing only plan ahead; a snooze is for a break due or on screen.
@Suite struct SnoozeCountTests {
    static let t0 = Date(timeIntervalSince1970: 1_000_000)

    func scheduler(snoozes: Int?) -> BreakScheduler {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var settings = BreakSettings()
        settings.snoozesPerDay = snoozes
        return BreakScheduler(settings: settings, now: Self.t0, calendar: calendar)
    }

    func run(_ breaks: inout BreakScheduler, _ seconds: Int, from start: Date = t0) -> Date {
        var now = start
        for _ in 0..<seconds {
            now += 1
            _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        }
        return now
    }

    @Test func planningAheadUsesNoSnooze() {
        var breaks = scheduler(snoozes: 1)
        let now = run(&breaks, 300)
        #expect(breaks.postpone(900, now: now) == [])
        #expect(breaks.snoozesToday == 0)
        #expect(breaks.focusUntilBreak == 1800)
    }

    @Test func planningAheadWorksWithNoSnoozesLeft() {
        var breaks = scheduler(snoozes: 1)
        var now = run(&breaks, 1195)
        #expect(breaks.postpone(60, now: now) != nil)
        #expect(!breaks.canPostpone)
        // Back to focusing, well before the break: still allowed, still free.
        now = run(&breaks, 5, from: now)
        #expect(breaks.phase == .focusing)
        #expect(breaks.postpone(300, now: now) == [])
        #expect(breaks.snoozesToday == 1)
    }

    @Test func aDueOrShowingBreakUsesASnooze() {
        var countdown = scheduler(snoozes: nil)
        _ = countdown.postpone(60, now: run(&countdown, 1195))
        #expect(countdown.snoozesToday == 1)
        var onBreak = scheduler(snoozes: nil)
        _ = onBreak.postpone(60, now: run(&onBreak, 1200))
        #expect(onBreak.snoozesToday == 1)
    }

    @Test func aPauseIsNotDueEither() {
        var breaks = scheduler(snoozes: 1)
        let now = run(&breaks, 300)
        breaks.pause(until: now + 600, now: now)
        #expect(breaks.postpone(60, now: now) == [])
        #expect(breaks.snoozesToday == 0)
    }

    /// The Breaks page's +Nm buttons: off only when a due break has no snoozes left.
    @Test func thePageKnowsWhenASnoozeIsNeeded() {
        var breaks = scheduler(snoozes: 1)
        var now = run(&breaks, 300)
        #expect(!breaks.postponeUsesSnooze)
        now = run(&breaks, 895, from: now)
        #expect(breaks.postponeUsesSnooze)
        #expect(breaks.canPostponeNow)
        _ = breaks.postpone(60, now: now)
        #expect(!breaks.postponeUsesSnooze)
        #expect(breaks.canPostponeNow)
        now = run(&breaks, 50, from: now)
        #expect(breaks.postponeUsesSnooze)
        #expect(!breaks.canPostponeNow)
    }
}

/// A new day starts when the local date changes, not when the time zone does; a relaunch just after midnight keeps
/// its progress.
@Suite struct BreakDayTests {
    func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    func at(_ calendar: Calendar, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute))!
    }

    func tick(_ breaks: inout BreakScheduler, _ now: Date) {
        _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
    }

    @Test func progressSavedJustBeforeMidnightIsRestoredJustAfter() {
        let utc = calendar("UTC")
        var old = BreakScheduler(now: at(utc, 30, 23, 40), calendar: utc)
        old.setFocus(900, breakNumber: 3)
        let progress = old.progress(now: at(utc, 30, 23, 58))
        var fresh = BreakScheduler(now: at(utc, 31, 0, 1), calendar: utc)
        fresh.restore(progress: progress, now: at(utc, 31, 0, 1))
        #expect(fresh.focusSeconds == 900)
        #expect(fresh.breakNumber == 3)
    }

    @Test func progressFromLongBeforeMidnightIsNot() {
        let utc = calendar("UTC")
        var old = BreakScheduler(now: at(utc, 30, 23, 0), calendar: utc)
        old.setFocus(900, breakNumber: 3)
        let progress = old.progress(now: at(utc, 30, 23, 50))
        var fresh = BreakScheduler(now: at(utc, 31, 0, 10), calendar: utc)
        fresh.restore(progress: progress, now: at(utc, 31, 0, 10))
        #expect(fresh.breakNumber == 1)
    }

    @Test func flyingWestDoesNotStartANewDay() {
        var breaks = BreakScheduler(now: at(calendar("America/Chicago"), 30, 10), calendar: calendar("America/Chicago"))
        breaks.restore(day: breaks.day, snoozes: 2, skipped: 1, pausedUntil: nil, now: at(calendar("America/Chicago"), 30, 10))
        // Landed in Los Angeles: 8:00 on the same date. The day's counts stay.
        breaks.calendar = calendar("America/Los_Angeles")
        tick(&breaks, at(calendar("America/Chicago"), 30, 10, 1))
        #expect(breaks.snoozesToday == 2)
        #expect(breaks.skippedToday == 1)
        // Local midnight in Los Angeles starts the new day.
        tick(&breaks, at(calendar("America/Los_Angeles"), 31, 0, 1))
        #expect(breaks.snoozesToday == 0)
        #expect(breaks.skippedToday == 0)
    }

    @Test func todaysCountsSurviveARelaunchInAnotherTimeZone() {
        // Saved in Chicago on 30 October; relaunched in Honolulu at 18:00 on 30 October, its local date.
        let old = BreakScheduler(now: at(calendar("America/Chicago"), 30, 10), calendar: calendar("America/Chicago"))
        let honolulu = calendar("Pacific/Honolulu")
        var fresh = BreakScheduler(now: at(honolulu, 30, 18), calendar: honolulu)
        fresh.restore(day: old.day, snoozes: 2, skipped: 1, pausedUntil: nil, now: at(honolulu, 30, 18))
        #expect(fresh.snoozesToday == 2)
        #expect(fresh.skippedToday == 1)
    }
}

/// The apps a call can ring in, and the names the island gives them.
@Suite struct CallAppsTests {
    @Test func knownCallAppsAndTheirHelpersAreNamed() {
        #expect(CallApps.knownName(bundleID: "us.zoom.xos") == "Zoom")
        #expect(CallApps.knownName(bundleID: "com.tinyspeck.slackmacgap.helper") == "Slack")
        #expect(CallApps.knownName(bundleID: "com.apple.FaceTime") == "FaceTime")
        #expect(CallApps.knownName(bundleID: "com.apple.mobilephone") == "Phone")
        #expect(CallApps.knownName(bundleID: "com.microsoft.teams2") == "Microsoft Teams")
        #expect(CallApps.knownName(bundleID: "com.hnc.Discord") == "Discord")
        #expect(CallApps.knownName(bundleID: "Cisco-Systems.Spark") == "Webex")
    }

    @Test func browsersAreNotCallApps() {
        #expect(CallApps.knownName(bundleID: "com.google.Chrome") == nil)
        #expect(CallApps.knownName(bundleID: "com.google.Chrome.helper") == nil)
        #expect(CallApps.knownName(bundleID: "com.apple.Safari") == nil)
        #expect(CallApps.knownName(bundleID: nil) == nil)
        // A prefix that is not a dot boundary is another app.
        #expect(CallApps.knownName(bundleID: "us.zoom.xosother") == nil)
    }

    @Test func theNameOnTheIslandPrefersTheKnownNameThenTheAppsOwnWithoutHelper() {
        #expect(CallApps.displayName(bundleID: "us.zoom.xos", localizedName: "zoom.us") == "Zoom")
        #expect(CallApps.displayName(bundleID: "com.google.Chrome.helper",
                                     localizedName: "Google Chrome Helper (Renderer)") == "Google Chrome")
        #expect(CallApps.displayName(bundleID: nil, localizedName: "Arc Helper") == "Arc")
        #expect(CallApps.displayName(bundleID: nil, localizedName: "Around") == "Around")
        #expect(CallApps.displayName(bundleID: nil, localizedName: nil) == nil)
        #expect(CallApps.displayName(bundleID: nil, localizedName: " ") == nil)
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

/// A call ringing during a break: an Answer call button that ends the break without counting a skip.
@Suite struct AnswerCallTests {
    static let t0 = Date(timeIntervalSince1970: 1_000_000)

    func output(_ bundleID: String?, playing: Bool = true) -> AudioProcessInput {
        AudioProcessInput(pid: 200, isRunningInput: false, isRunningOutput: playing, bundleID: bundleID)
    }

    @Test func onlyCallAppsPlayingCount() {
        let processes = [output("com.tinyspeck.slackmacgap.helper"), output("com.google.Chrome.helper"),
                         output("us.zoom.xos", playing: false), output(nil)]
        #expect(CallApps.playing(processes) == ["Slack"])
    }

    @Test func aCallAppThatStartsPlayingDuringTheBreakIsOffered() {
        #expect(CallApps.newlyPlaying(atStart: [], now: ["Zoom"]) == "Zoom")
        #expect(CallApps.newlyPlaying(atStart: ["Slack"], now: ["Slack", "FaceTime"]) == "FaceTime")
        // Already playing when the break began (an app that keeps an output open): not a ring.
        #expect(CallApps.newlyPlaying(atStart: ["Slack"], now: ["Slack"]) == nil)
        #expect(CallApps.newlyPlaying(atStart: [], now: []) == nil)
    }

    func onBreak(_ enforcement: BreakEnforcement) -> (BreakScheduler, Date) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var settings = BreakSettings()
        settings.enforcement = enforcement
        var breaks = BreakScheduler(settings: settings, now: Self.t0, calendar: calendar)
        var now = Self.t0
        for _ in 0..<1200 {
            now += 1
            _ = breaks.tick(now: now, input: BreakInput(secondsSinceInput: 0, secondsSinceTyping: 1_000))
        }
        return (breaks, now)
    }

    @Test(arguments: [BreakEnforcement.casual, .balanced, .hardcore])
    func answeringEndsTheBreakWithoutASkip(enforcement: BreakEnforcement) {
        var (breaks, now) = onBreak(enforcement)
        #expect(breaks.isOnBreak)
        #expect(breaks.answerCall(now: now + 1) == [.breakEnded(taken: false)])
        #expect(!breaks.isOnBreak)
        #expect(breaks.skippedToday == 0)
        #expect(breaks.consecutiveMisses == 0)
        // The same break waits in the call pause and comes back after it.
        #expect(breaks.breakNumber == 1)
        #expect(breaks.phase == .paused(.meeting))
    }

    @Test func nothingToAnswerOutsideABreak() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var breaks = BreakScheduler(now: Self.t0, calendar: calendar)
        #expect(breaks.answerCall(now: Self.t0) == [])
        #expect(breaks.phase == .focusing)
    }
}

/// Settings' Test the muffle: it brings up the macOS prompt outside a break, or asks for music first.
@Suite struct MuffleTestTests {
    @Test func nothingPlayingAsksForMusic() {
        #expect(BreakMusicPolicy.muffleTestNote(started: false) == "Play some music first")
    }

    @Test func aStartedTestSaysNothing() {
        // The muffle itself is the answer, and the permission row updates once the tap hears sound or not.
        #expect(BreakMusicPolicy.muffleTestNote(started: true) == nil)
    }

    @Test func theTestLastsFiveSeconds() {
        #expect(BreakMusicPolicy.muffleTestSeconds == 5)
    }
}

/// Isaac: "append a small countdown timer to my mouse, sometimes I miss the countdown notif in the menu bar".
@Suite struct PointerCountdownTests {
    let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let size = CGSize(width: 44, height: 22)

    @Test func theLabelSitsRightOfAndBelowThePointer() {
        // AppKit coordinates: y grows upward, so below is a lower y.
        let frame = PointerCountdownLayout.frame(pointer: CGPoint(x: 600, y: 500), size: size, screen: screen)
        #expect(frame.minX == 616)
        #expect(frame.maxY == 484)
        #expect(frame.size == size)
    }

    @Test func itStaysOnTheScreenAtTheEdges() {
        let corner = PointerCountdownLayout.frame(pointer: CGPoint(x: 1435, y: 5), size: size, screen: screen)
        #expect(screen.contains(corner))
        // Flipped to the other side of the pointer rather than over it.
        #expect(corner.maxX <= 1435 - 16)
        #expect(corner.minY >= 5 + 16)
    }

    @Test func itWorksOnASecondScreen() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let frame = PointerCountdownLayout.frame(pointer: CGPoint(x: -1000, y: 600), size: size, screen: left)
        #expect(frame.minX == -984)
        #expect(left.contains(frame))
    }

    @Test func theLabelReadsTheSecondsLeft() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(PointerCountdownLayout.seconds(until: now + 9, now: now) == "9")
        #expect(PointerCountdownLayout.seconds(until: now + 8.2, now: now) == "9")
        #expect(PointerCountdownLayout.seconds(until: now - 1, now: now) == "0")
    }
}
