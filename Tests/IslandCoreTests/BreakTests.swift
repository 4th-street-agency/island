import Foundation
import Testing
@testable import IslandCore

/// Drives a scheduler one tick per second, the way `BreaksFeature` does, with injected dates.
private struct Rig {
    static let t0 = Date(timeIntervalSince1970: 1_000_000)
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    var scheduler: BreakScheduler
    var now: Date

    init(_ settings: BreakSettings = BreakSettings(), now: Date = Rig.t0, calendar: Calendar = Rig.utc) {
        self.now = now
        scheduler = BreakScheduler(settings: settings, now: now, calendar: calendar)
    }

    /// Moves the clock with no ticks in between, as when the Mac sleeps.
    mutating func jump(_ seconds: TimeInterval) {
        now += seconds
    }

    /// `idleSince` and `typingSince` are when the last input and the last key or drag happened; nil means input
    /// this very second (idle) or no typing for a long while (typing).
    @discardableResult
    mutating func run(_ seconds: Int, idleSince: Date? = nil, typingSince: Date? = nil,
                      paused: BreakPauseReason = .none) -> [BreakEvent] {
        var events: [BreakEvent] = []
        for _ in 0..<seconds {
            now += 1
            let input = BreakInput(secondsSinceInput: idleSince.map { now.timeIntervalSince($0) } ?? 0,
                                   secondsSinceTyping: typingSince.map { now.timeIntervalSince($0) } ?? 1_000,
                                   pausedReason: paused)
            events += scheduler.tick(now: now, input: input)
        }
        return events
    }

    /// Runs until the first break starts: 1200 s of focus with the default settings.
    @discardableResult
    mutating func runToBreak() -> [BreakEvent] {
        let events = run(Int(scheduler.settings.interval))
        return events
    }
}

@Suite struct BreakSettingsTests {
    @Test func defaultsMatchTheSpec() {
        let settings = BreakSettings()
        #expect(settings.interval == 1200)
        #expect(settings.shortDuration == 45)
        #expect(settings.longBreaksEnabled)
        #expect(settings.longEvery == 4)
        #expect(settings.longDuration == 180)
        #expect(settings.enforcement == .balanced)
        #expect(settings.snoozesPerDay == nil)
        #expect(settings.countdownLead == 10)
        #expect(settings.idleStop == 120)
        #expect(settings.waitForTyping)
        #expect(settings.typingQuiet == 2)
        #expect(settings.typingMaxWait == 60)
        #expect(settings.smartPauseCooldown == 60)
    }

    @Test func everyFourthBreakIsLong() {
        let settings = BreakSettings()
        #expect((1...8).map(settings.kind(ofBreak:)) == [.short, .short, .short, .long, .short, .short, .short, .long])
        #expect(settings.duration(of: .short) == 45)
        #expect(settings.duration(of: .long) == 180)
    }

    @Test func longBreaksOffMeansEveryBreakIsShort() {
        var settings = BreakSettings()
        settings.longBreaksEnabled = false
        #expect((1...8).allSatisfy { settings.kind(ofBreak: $0) == .short })
        settings.longBreaksEnabled = true
        settings.longEvery = 0
        #expect(settings.kind(ofBreak: 4) == .short)
    }
}

@Suite struct BreakSchedulerTests {
    // MARK: Focus

    @Test func focusAccruesOneSecondPerActiveTick() {
        var rig = Rig()
        rig.run(30)
        #expect(rig.scheduler.focusSeconds == 30)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.breakNumber == 1)
    }

    @Test func noInputForTwoMinutesStopsTheCount() {
        var rig = Rig()
        rig.run(10)
        // Idle but within the idle stop: still counts (reading, watching).
        let since = rig.now
        rig.run(20, idleSince: since)
        #expect(rig.scheduler.focusSeconds == 30)
        // Past the break duration the away time is a natural break (tested below); here the long break is due, so
        // a 2 minute idle stops the count without resetting it.
        var long = Rig()
        long.scheduler.setFocus(0, breakNumber: 4)
        long.run(10)
        let away = long.now
        long.run(119, idleSince: away)
        #expect(long.scheduler.focusSeconds == 129)
        long.run(40, idleSince: away)
        #expect(long.scheduler.focusSeconds == 129)
        #expect(long.scheduler.breakNumber == 4)
    }

    /// A screen recording holds breaks the way a call does (2026-10-26), so no break screen lands in a recording.
    @Test func aScreenRecordingStopsTheCount() {
        var rig = Rig()
        rig.run(10)
        rig.run(30, paused: .recording)
        #expect(rig.scheduler.focusSeconds == 10)
        #expect(rig.scheduler.phase == .paused(.recording))
        rig.run(5)
        #expect(rig.scheduler.phase == .focusing)
    }

    @Test func pausesStopTheCount() {
        var rig = Rig()
        rig.run(10)
        rig.run(30, paused: .meeting)
        #expect(rig.scheduler.focusSeconds == 10)
        #expect(rig.scheduler.phase == .paused(.meeting))
        rig.run(30, paused: .fullScreen)
        #expect(rig.scheduler.focusSeconds == 10)
        #expect(rig.scheduler.phase == .paused(.fullScreen))
        rig.run(5)
        #expect(rig.scheduler.focusSeconds == 15)
        #expect(rig.scheduler.phase == .focusing)
    }

    // MARK: Natural breaks

    @Test func beingAwayForTheAwayThresholdCountsAsTakingTheBreak() {
        // Away is the Mac asleep or stalled (a gap between ticks); idle with the screen on only pauses.
        var rig = Rig()
        rig.run(600)
        rig.jump(299)
        let events = rig.run(1)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.skippedToday == 0)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(events.isEmpty)
    }

    @Test func aLongAwayIsOneNaturalBreakNotMany() {
        var rig = Rig()
        rig.run(600)
        rig.jump(599)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.focusSeconds == 0)
        // Back at the Mac: counting starts again.
        rig.run(10)
        #expect(rig.scheduler.focusSeconds == 10)
        #expect(rig.scheduler.breakNumber == 2)
    }

    @Test func aShortAwayIsNotABreak() {
        // 45 s, 2 min and 4 min of reading never reset focus (the idle stop only holds it after 2 minutes).
        for (seconds, focus) in [(44, 644.0), (45, 645.0), (120, 719.0), (240, 719.0)] {
            var rig = Rig()
            rig.run(600)
            let away = rig.now
            rig.run(seconds, idleSince: away)
            #expect(rig.scheduler.breakNumber == 1)
            #expect(rig.scheduler.focusSeconds == focus)
        }
    }

    @Test func theUpcomingLongBreakStillNeedsTheFullAwayThreshold() {
        var rig = Rig()
        rig.scheduler.setFocus(600, breakNumber: 4)
        rig.jump(179)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 4)
        rig.jump(299)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 5)
        #expect(rig.scheduler.focusSeconds == 0)
    }

    @Test func stayingIdleAfterABreakDoesNotCountAnother() {
        var rig = Rig()
        rig.runToBreak()
        // No input from the start of the break until well after it ends.
        let away = rig.now
        rig.run(45, idleSince: away)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.breakNumber == 2)
        rig.run(60, idleSince: away)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.focusSeconds == 0)
    }

    // MARK: Countdown and start

    @Test func countdownStartsTenSecondsBeforeTheBreak() {
        var rig = Rig()
        #expect(rig.run(1189).isEmpty)
        let events = rig.run(1)
        #expect(events == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.scheduler.phase == .countdown(until: rig.now + 10))
    }

    @Test func theBreakStartsWhenTheCountdownEnds() {
        var rig = Rig()
        rig.run(1190)
        #expect(rig.run(9).isEmpty)
        let events = rig.run(1)
        #expect(events == [.breakStarted(kind: .short, duration: 45)])
        #expect(rig.scheduler.phase == .onBreak(kind: .short, endsAt: rig.now + 45))
    }

    @Test func noCountdownWhenTheLeadIsZero() {
        var settings = BreakSettings()
        settings.countdownLead = 0
        var rig = Rig(settings)
        let events = rig.run(1200)
        #expect(events == [.breakStarted(kind: .short, duration: 45)])
    }

    @Test func theFourthBreakIsLong() {
        var rig = Rig()
        rig.scheduler.setFocus(1199, breakNumber: 4)
        let events = rig.run(11)
        #expect(events.contains(.breakStarted(kind: .long, duration: 180)))
        #expect(rig.scheduler.phase == .onBreak(kind: .long, endsAt: rig.now + 180))
    }

    // MARK: Waiting for typing

    @Test func aDueBreakWaitsForTypingToStop() {
        var rig = Rig()
        rig.run(1190)
        // Typing through the countdown and past the due time.
        for _ in 0..<15 { rig.run(1, typingSince: rig.now) }
        guard case .waitingForTyping = rig.scheduler.phase else {
            Issue.record("expected to wait for typing, got \(rig.scheduler.phase)")
            return
        }
        // One second after the last key: still waiting.
        let lastKey = rig.now
        #expect(rig.run(1, typingSince: lastKey).isEmpty)
        // Two seconds: the break starts.
        #expect(rig.run(1, typingSince: lastKey) == [.breakStarted(kind: .short, duration: 45)])
    }

    @Test func typingWaitsAtMostAMinute() {
        var rig = Rig()
        rig.run(1199)
        rig.run(1, typingSince: rig.now)
        guard case .waitingForTyping(let since) = rig.scheduler.phase else {
            Issue.record("expected to wait for typing")
            return
        }
        var events: [BreakEvent] = []
        for _ in 0..<59 { events += rig.run(1, typingSince: rig.now) }
        #expect(events.isEmpty)
        #expect(rig.run(1, typingSince: rig.now) == [.breakStarted(kind: .short, duration: 45)])
        #expect(rig.now.timeIntervalSince(since) == 60)
    }

    @Test func notWaitingForTypingStartsAtOnce() {
        var settings = BreakSettings()
        settings.waitForTyping = false
        var rig = Rig(settings)
        rig.run(1199)
        #expect(rig.run(1, typingSince: rig.now) == [.breakStarted(kind: .short, duration: 45)])
    }

    // MARK: Smart pause

    @Test func aPauseDuringTheCountdownCancelsItAndHolds() {
        var rig = Rig()
        rig.run(1195)
        #expect(rig.scheduler.phase == .countdown(until: Rig.t0 + 1200))
        let events = rig.run(600, paused: .meeting)
        #expect(events.isEmpty)
        #expect(rig.scheduler.phase == .paused(.meeting))
        #expect(rig.scheduler.focusSeconds == 1195)
    }

    @Test func aDueBreakWaitsAMinuteAfterASmartPauseEnds() {
        var rig = Rig()
        rig.run(1195)
        rig.run(600, paused: .fullScreen)
        let resumed = rig.now + 1
        // The countdown comes 10 s before the minute is up, and the break at the minute.
        #expect(rig.run(50).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(9).isEmpty)
        #expect(rig.run(1) == [.breakStarted(kind: .short, duration: 45)])
        #expect(rig.now.timeIntervalSince(resumed) == 60)
        #expect(rig.scheduler.cooldownUntil == nil)
    }

    @Test func manualPauseHoldsUntilItsTime() {
        var rig = Rig()
        rig.run(1195)
        let until = rig.now + 1800
        rig.scheduler.pause(until: until, now: rig.now)
        #expect(rig.scheduler.phase == .paused(.manual(until: until)))
        #expect(rig.run(1799).isEmpty)
        #expect(rig.scheduler.phase == .paused(.manual(until: until)))
        #expect(rig.scheduler.focusSeconds == 1195)
        rig.run(1)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.manualPauseUntil == nil)
        #expect(rig.scheduler.cooldownUntil == rig.now + 60)
    }

    @Test func resumeEndsAManualPause() {
        var rig = Rig()
        rig.run(100)
        rig.scheduler.pause(until: rig.now + 3600, now: rig.now)
        rig.run(10)
        rig.scheduler.resume(now: rig.now)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.manualPauseUntil == nil)
        rig.run(10)
        #expect(rig.scheduler.focusSeconds == 110)
    }

    // MARK: The break

    @Test func theEndOfABreakMarksItTakenAndResetsFocus() {
        var rig = Rig()
        rig.runToBreak()
        #expect(rig.run(44).isEmpty)
        #expect(rig.run(1) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.lastBreakAt == rig.now)
    }

    @Test func focusDoesNotCountDuringABreak() {
        var rig = Rig()
        rig.runToBreak()
        rig.run(20)
        #expect(rig.scheduler.focusSeconds == 1200)
    }

    @Test func startNowBeginsTheUpcomingBreak() {
        var rig = Rig()
        rig.run(300)
        #expect(rig.scheduler.startNow(now: rig.now) == [.breakStarted(kind: .short, duration: 45)])
        #expect(rig.scheduler.phase == .onBreak(kind: .short, endsAt: rig.now + 45))
        // Already on a break: nothing more.
        #expect(rig.scheduler.startNow(now: rig.now).isEmpty)
    }

    @Test func startNowCanRunAShorterBreak() {
        var rig = Rig()
        #expect(rig.scheduler.startNow(now: rig.now, duration: 8) == [.breakStarted(kind: .short, duration: 8)])
        #expect(rig.scheduler.breakStartedAt == rig.now)
        #expect(rig.scheduler.phase == .onBreak(kind: .short, endsAt: rig.now + 8))
        #expect(rig.run(7).isEmpty)
        #expect(rig.run(1) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.breakStartedAt == nil)
    }

    @Test func endBreakFinishesItAsTaken() {
        var rig = Rig()
        rig.runToBreak()
        rig.run(3)
        #expect(rig.scheduler.endBreak(now: rig.now) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.endBreak(now: rig.now).isEmpty)
    }

    @Test func aCallDuringABreakEndsItAndBringsItBackAfter() {
        var rig = Rig()
        rig.runToBreak()
        rig.run(10)
        // The meeting signal turns on mid-break: the break ends at once, neither taken nor skipped.
        #expect(rig.run(1, paused: .meeting) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.phase == .paused(.meeting))
        #expect(rig.scheduler.breakNumber == 1)
        #expect(rig.scheduler.breakStartedAt == nil)
        #expect(rig.scheduler.skippedToday == 0)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(rig.run(600, paused: .meeting).isEmpty)
        // After the call: the one-minute cooldown, its countdown, then the same break.
        #expect(rig.run(50).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(9).isEmpty)
        #expect(rig.run(1) == [.breakStarted(kind: .short, duration: 45)])
    }

    @Test func aFullScreenAppDuringABreakDoesNotEndIt() {
        var rig = Rig()
        rig.runToBreak()
        #expect(rig.run(44, paused: .fullScreen).isEmpty)
        #expect(rig.run(1, paused: .fullScreen) == [.breakEnded(taken: true)])
    }

    @Test func aBreakStartedByHandIsNotEndedByACall() {
        var rig = Rig()
        rig.run(100)
        #expect(rig.scheduler.startNow(now: rig.now) == [.breakStarted(kind: .short, duration: 45)])
        // The call starts mid-break: a break Isaac asked for stays, and ends on time as taken.
        #expect(rig.run(40, paused: .meeting).isEmpty)
        #expect(rig.scheduler.isOnBreak)
        #expect(rig.run(5, paused: .meeting) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.breakNumber == 2)
    }

    @Test func onlyTheBreakStartedByHandIgnoresCalls() {
        var rig = Rig()
        rig.run(100)
        rig.scheduler.startNow(now: rig.now)
        rig.scheduler.endBreak(now: rig.now)
        // The next break is a scheduled one, and yields to a call again.
        rig.runToBreak()
        #expect(rig.scheduler.isOnBreak)
        #expect(rig.run(1, paused: .meeting) == [.breakEnded(taken: false)])
    }

    @Test(arguments: [BreakPauseReason.meeting, .fullScreen])
    func idleTimeDuringASmartPauseIsNotABreak(reason: BreakPauseReason) {
        var rig = Rig()
        // One skipped break on the books, to see the half hour of quiet not clear it.
        rig.runToBreak()
        rig.run(6)
        rig.scheduler.skip(now: rig.now)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.run(700)
        let number = rig.scheduler.breakNumber
        let focus = rig.scheduler.focusSeconds
        // A call or full screen video with nobody touching the Mac for 35 minutes (past every away rule)...
        let quietSince = rig.now
        rig.run(35 * 60, idleSince: quietSince, paused: reason)
        // ...and the moment it ends, still no input: none of that quiet counts as time away.
        let events = rig.run(5, idleSince: quietSince)
        #expect(events.isEmpty)
        #expect(rig.scheduler.breakNumber == number)
        #expect(rig.scheduler.focusSeconds == focus)
        #expect(rig.scheduler.consecutiveMisses == 1)
        #expect(rig.scheduler.phase == .focusing)
        // Back at the keyboard, the count carries on from where it was.
        rig.run(1)
        #expect(rig.scheduler.focusSeconds == focus + 1)
    }

    @Test func idleTimeAfterASmartPauseStillCountsFromWhenItEnded() {
        var rig = Rig()
        rig.run(700)
        // Nobody touches the Mac through the call or after it: the idle pause counts from when the call ended.
        let quietSince = rig.now
        rig.run(10 * 60, idleSince: quietSince, paused: .meeting)
        rig.run(119, idleSince: quietSince)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.run(1, idleSince: quietSince) == [.pausedForIdle])
        #expect(rig.scheduler.phase == .paused(.idle))
        #expect(rig.scheduler.breakNumber == 1)
    }

    // MARK: Postpone

    @Test func postponingEndsTheBreakAndPushesItLater() {
        var rig = Rig()
        rig.runToBreak()
        #expect(rig.scheduler.postpone(60, now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.snoozesToday == 1)
        #expect(rig.scheduler.breakNumber == 1)
        #expect(rig.scheduler.focusUntilBreak == 60)
        // The same break comes back after another minute of focus, with its countdown.
        #expect(rig.run(49).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(10) == [.breakStarted(kind: .short, duration: 45)])
    }

    @Test func postponingBeforeTheBreakAddsToWhatIsLeft() {
        var rig = Rig()
        rig.run(300)
        #expect(rig.scheduler.postpone(300, now: rig.now) == [])
        #expect(rig.scheduler.focusUntilBreak == 1200)
    }

    @Test func snoozesStopAtTheDailyLimit() {
        var settings = BreakSettings()
        settings.snoozesPerDay = 2
        var rig = Rig(settings)
        #expect(rig.scheduler.snoozesLeft == 2)
        // Each snooze of a due break (in its countdown) uses one.
        rig.run(1195)
        #expect(rig.scheduler.postpone(60, now: rig.now) != nil)
        rig.run(50)
        #expect(rig.scheduler.postpone(60, now: rig.now) != nil)
        #expect(rig.scheduler.snoozesLeft == 0)
        #expect(!rig.scheduler.canPostpone)
        rig.run(50)
        let before = rig.scheduler.focusUntilBreak
        #expect(rig.scheduler.postpone(60, now: rig.now) == nil)
        #expect(rig.scheduler.snoozesToday == 2)
        #expect(rig.scheduler.focusUntilBreak == before)
    }

    @Test func unlimitedSnoozes() {
        var rig = Rig()
        for _ in 0..<50 { #expect(rig.scheduler.postpone(60, now: rig.now) != nil) }
        #expect(rig.scheduler.snoozesLeft == nil)
        #expect(rig.scheduler.canPostpone)
    }

    @Test func onlyATakenBreakResetsMisses() {
        var rig = Rig()
        rig.runToBreak()
        rig.scheduler.postpone(60, now: rig.now)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.run(60)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.run(45)
        #expect(rig.scheduler.consecutiveMisses == 0)
    }

    // MARK: Skip

    @Test func casualSkipsAtOnce() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.runToBreak()
        #expect(rig.scheduler.canSkip(now: rig.now))
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.skippedToday == 1)
        #expect(rig.scheduler.consecutiveMisses == 1)
    }

    @Test func balancedSkipsAfterFiveSeconds() {
        var rig = Rig()
        rig.runToBreak()
        rig.run(4)
        #expect(!rig.scheduler.canSkip(now: rig.now))
        #expect(rig.scheduler.skip(now: rig.now).isEmpty)
        #expect(rig.scheduler.skippedToday == 0)
        rig.run(1)
        #expect(rig.scheduler.canSkip(now: rig.now))
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.skippedToday == 1)
    }

    @Test func hardcoreNeverSkips() {
        var settings = BreakSettings()
        settings.enforcement = .hardcore
        var rig = Rig(settings)
        rig.runToBreak()
        rig.run(30)
        #expect(!rig.scheduler.canSkip(now: rig.now))
        #expect(rig.scheduler.skip(now: rig.now).isEmpty)
        #expect(rig.scheduler.phase == .onBreak(kind: .short, endsAt: Rig.t0 + 1200 + 45))
    }

    @Test func nothingToSkipOutsideABreak() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.run(100)
        #expect(!rig.scheduler.canSkip(now: rig.now))
        #expect(rig.scheduler.skip(now: rig.now).isEmpty)
    }

    // MARK: Overtime

    @Test func overtimeFiresOnceAtTwoMisses() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.runToBreak()
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false)])
        rig.runToBreak()
        // 2400 s of focus and two countdowns since the start, with no break taken: 40 minutes.
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false), .overtime(minutes: 40)])
        rig.runToBreak()
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.consecutiveMisses == 3)
    }

    @Test func overtimeCountsPostponesAndCanFireAgainAfterABreak() {
        var rig = Rig()
        rig.runToBreak()
        #expect(rig.scheduler.postpone(60, now: rig.now) == [.breakEnded(taken: false)])
        rig.run(60)
        #expect(rig.scheduler.postpone(60, now: rig.now) == [.breakEnded(taken: false), .overtime(minutes: 21)])
        rig.run(60)
        rig.run(45)
        #expect(rig.scheduler.consecutiveMisses == 0)
        rig.runToBreak()
        rig.scheduler.postpone(60, now: rig.now)
        rig.run(60)
        let events = rig.scheduler.postpone(60, now: rig.now) ?? []
        #expect(events.contains(.overtime(minutes: 21)))
    }

    @Test func postponingEarlyIsNotAMiss() {
        var rig = Rig()
        rig.run(300)
        #expect(rig.scheduler.postpone(300, now: rig.now) == [])
        #expect(rig.scheduler.postpone(300, now: rig.now) == [])
        #expect(rig.scheduler.consecutiveMisses == 0)
        // Planning ahead uses no snooze (stress test 2026-10-30); the break still moves.
        #expect(rig.scheduler.snoozesToday == 0)
        #expect(rig.scheduler.focusUntilBreak == 1500)
    }

    @Test func postponingWhilePausedIsNotAMiss() {
        var rig = Rig()
        rig.run(1195)
        rig.run(1, paused: .meeting)
        #expect(rig.scheduler.postpone(60, now: rig.now) == [])
        #expect(rig.scheduler.consecutiveMisses == 0)
    }

    @Test func postponingADueBreakIsAMiss() {
        var rig = Rig()
        // In the countdown.
        rig.run(1195)
        #expect(rig.scheduler.postpone(60, now: rig.now) == [])
        #expect(rig.scheduler.consecutiveMisses == 1)
        // Waiting for typing, 60 s of focus later (a due break comes back `seconds` after the postpone).
        rig.run(60, typingSince: rig.now + 59)
        #expect(rig.scheduler.phase == .waitingForTyping(since: rig.now))
        #expect(rig.scheduler.postpone(60, now: rig.now) == [.overtime(minutes: 20)])
        #expect(rig.scheduler.consecutiveMisses == 2)
    }

    // MARK: The day

    @Test func skipsAndSnoozesResetAtMidnight() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        settings.snoozesPerDay = 1
        // 23:30 UTC.
        let evening = Rig.utc.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 23, minute: 30))!
        var rig = Rig(settings, now: evening)
        rig.runToBreak()
        rig.scheduler.postpone(60, now: rig.now)
        rig.run(60)
        rig.scheduler.skip(now: rig.now)
        #expect(rig.scheduler.skippedToday == 1)
        #expect(!rig.scheduler.canPostpone)
        // Past midnight (00:05).
        rig.run(900)
        #expect(rig.scheduler.skippedToday == 0)
        #expect(rig.scheduler.snoozesToday == 0)
        #expect(rig.scheduler.canPostpone)
    }

    @Test func midnightIsLocal() {
        var chicago = Calendar(identifier: .gregorian)
        chicago.timeZone = TimeZone(identifier: "America/Chicago")!
        var settings = BreakSettings()
        settings.enforcement = .casual
        // 23:30 in Chicago is 04:30 UTC, well past UTC midnight.
        let evening = chicago.date(from: DateComponents(year: 2026, month: 9, day: 30, hour: 23, minute: 30))!
        var rig = Rig(settings, now: evening, calendar: chicago)
        rig.runToBreak()
        rig.scheduler.skip(now: rig.now)
        rig.run(300)
        #expect(rig.scheduler.skippedToday == 1)
        // 00:05 in Chicago.
        rig.run(600)
        #expect(rig.scheduler.skippedToday == 0)
    }

    // MARK: More pauses and away time

    @Test func aPauseWhileWaitingForTypingCancelsTheWait() {
        var rig = Rig()
        rig.run(1199)
        rig.run(1, typingSince: rig.now)
        guard case .waitingForTyping = rig.scheduler.phase else {
            Issue.record("expected to wait for typing")
            return
        }
        #expect(rig.run(30, paused: .meeting).isEmpty)
        #expect(rig.scheduler.phase == .paused(.meeting))
    }

    @Test func readingDuringTheCountdownStillStartsTheBreak() {
        var rig = Rig()
        rig.run(1150)
        // Reading with no input is not being away: the countdown runs, then the break starts as scheduled.
        let away = rig.now
        #expect(rig.run(45, idleSince: away) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(5, idleSince: away) == [.breakStarted(kind: .short, duration: 45)])
        #expect(rig.scheduler.breakNumber == 1)
    }

    @Test func resumingDelaysADueBreakByTheCooldown() {
        var rig = Rig()
        rig.run(1195)
        rig.scheduler.pause(until: rig.now + 3600, now: rig.now)
        rig.run(10)
        rig.scheduler.resume(now: rig.now)
        #expect(rig.run(49).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(10) == [.breakStarted(kind: .short, duration: 45)])
    }

    // MARK: Natural break rule (half the interval)

    @Test func aShortFocusThenAwayOnlyResetsFocus() {
        var rig = Rig()
        rig.run(300)
        rig.jump(299)
        #expect(rig.run(1).isEmpty)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 1)
        rig.run(10)
        #expect(rig.scheduler.focusSeconds == 10)
    }

    @Test func halfTheIntervalOfFocusMakesAnAbsenceABreak() {
        var rig = Rig()
        rig.run(600)
        rig.jump(299)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 2)
        var short = Rig()
        short.run(599)
        short.jump(299)
        short.run(1)
        #expect(short.scheduler.breakNumber == 1)
        #expect(short.scheduler.focusSeconds == 0)
    }

    @Test func readingPausesAfterALongBreakDoNotMakeTheNextBreakLong() {
        var rig = Rig()
        rig.scheduler.setFocus(1199, breakNumber: 4)
        #expect(rig.run(11).contains(.breakStarted(kind: .long, duration: 180)))
        #expect(rig.run(180) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.breakNumber == 5)
        for _ in 0..<3 {
            rig.run(180)
            let away = rig.now
            rig.run(300, idleSince: away)
        }
        #expect(rig.scheduler.breakNumber == 5)
        #expect(rig.runToBreak().contains(.breakStarted(kind: .short, duration: 45)))
    }

    // MARK: Sleep

    @Test func aLongSleepIsANaturalBreak() {
        var rig = Rig()
        rig.runToBreak()
        rig.scheduler.postpone(60, now: rig.now)
        rig.run(30)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.jump(8 * 3600)
        // The key press that wakes the Mac: input this very second.
        #expect(rig.run(1).isEmpty)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(rig.scheduler.phase == .focusing)
    }

    @Test func aShortSleepDuringTheCountdownRunsItAgain() {
        var rig = Rig()
        rig.run(1195)
        rig.jump(30)
        #expect(rig.run(1).isEmpty)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(9).isEmpty)
        #expect(rig.run(1) == [.breakStarted(kind: .short, duration: 45)])
    }

    @Test func aShortSleepWhileWaitingForTypingGoesBackToFocusing() {
        var rig = Rig()
        rig.run(1199)
        rig.run(1, typingSince: rig.now)
        rig.jump(20)
        #expect(rig.run(1, typingSince: rig.now).isEmpty)
        #expect(rig.scheduler.phase == .focusing)
    }

    @Test func aSleepAfterLittleFocusOnlyResetsFocus() {
        var rig = Rig()
        rig.run(300)
        rig.jump(300)
        rig.run(1)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 1)
    }

    @Test func halfAnHourAwayClearsMisses() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.runToBreak()
        rig.scheduler.skip(now: rig.now)
        rig.run(60)
        rig.jump(20 * 60)
        rig.run(1)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.run(60)
        rig.jump(30 * 60)
        rig.run(1)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(rig.scheduler.breakNumber == 2)
    }

    @Test func noTicksAreCountedWhileAsleep() {
        var rig = Rig()
        rig.run(900)
        rig.scheduler.sleep(now: rig.now)
        // Display sleep: ticks keep coming (nobody at the keyboard), and count nothing.
        #expect(rig.run(2000, idleSince: rig.now - 10).isEmpty)
        #expect(rig.scheduler.focusSeconds == 900)
        #expect(rig.scheduler.wake(now: rig.now).isEmpty)
        #expect(rig.scheduler.focusSeconds == 0)
        #expect(rig.scheduler.breakNumber == 2)
        rig.run(5)
        #expect(rig.scheduler.focusSeconds == 5)
    }

    @Test func freshInputWhileAsleepIsAWakeEvenIfNoWakeNotificationCame() {
        var rig = Rig()
        rig.run(100)
        rig.scheduler.sleep(now: rig.now)
        // No wake() ever arrives, but the keyboard is in use again: one tick to wake, then focus counts.
        rig.run(1)
        #expect(rig.scheduler.focusSeconds == 100)
        rig.run(10)
        #expect(rig.scheduler.focusSeconds == 110)
    }

    @Test func freshInputAfterALongMissedWakeCountsTheTimeAwayAsABreak() {
        var rig = Rig()
        rig.run(900)
        rig.scheduler.sleep(now: rig.now)
        rig.jump(600)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.focusSeconds == 0)
        rig.run(5)
        #expect(rig.scheduler.focusSeconds == 5)
    }

    @Test func idleInputWhileAsleepStaysAsleep() {
        var rig = Rig()
        rig.run(100)
        rig.scheduler.sleep(now: rig.now)
        rig.run(60, idleSince: rig.now - 5)
        #expect(rig.scheduler.focusSeconds == 100)
    }

    @Test func halfAnHourWithNoInputClearsMissesWhateverTheFocus() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.runToBreak()
        rig.scheduler.skip(now: rig.now)
        rig.run(60)
        #expect(rig.scheduler.consecutiveMisses == 1)
        // Display awake, ticks keep coming, nobody there: the count only pauses, but the run of misses clears.
        let away = rig.now
        rig.run(29 * 60, idleSince: away)
        #expect(rig.scheduler.consecutiveMisses == 1)
        rig.run(61, idleSince: away)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(rig.scheduler.breakNumber == 2)
    }

    @Test func aBreakOnScreenAtSleepEndsAsTaken() {
        var rig = Rig()
        rig.runToBreak()
        rig.scheduler.sleep(now: rig.now)
        #expect(rig.run(45) == [.breakEnded(taken: true)])
        #expect(rig.scheduler.breakNumber == 2)
    }

    // MARK: Postponing a break started early

    @Test func postponingABreakStartedEarlyBringsItBackThatMuchLater() {
        var rig = Rig()
        rig.run(300)
        rig.scheduler.startNow(now: rig.now)
        #expect(rig.scheduler.postpone(60, now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.focusUntilBreak == 60)
        #expect(rig.run(49).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        #expect(rig.run(10) == [.breakStarted(kind: .short, duration: 45)])
    }

    // MARK: Settings, overtime floor, persistence

    @Test func shorteningTheIntervalLeavesAtLeastAMinute() {
        var rig = Rig()
        rig.run(1100)
        var settings = rig.scheduler.settings
        settings.interval = 600
        rig.scheduler.updateSettings(settings)
        #expect(rig.scheduler.focusUntilBreak == 60)
        #expect(rig.run(49).isEmpty)
        #expect(rig.run(1) == [.countdownStarted(secondsLeft: 10)])
        // Lengthening it leaves focus alone.
        var longer = Rig()
        longer.run(500)
        settings.interval = 2400
        longer.scheduler.updateSettings(settings)
        #expect(longer.scheduler.focusSeconds == 500)
        #expect(longer.scheduler.focusUntilBreak == 1900)
    }

    @Test func noOvertimeNudgeUnderAMinute() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var rig = Rig(settings)
        rig.run(10)
        rig.scheduler.startNow(now: rig.now)
        rig.scheduler.skip(now: rig.now)
        rig.scheduler.startNow(now: rig.now)
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false)])
        #expect(rig.scheduler.consecutiveMisses == 2)
        rig.run(120)
        rig.scheduler.startNow(now: rig.now)
        #expect(rig.scheduler.skip(now: rig.now) == [.breakEnded(taken: false), .overtime(minutes: 2)])
    }

    @Test func todaysCountsAndAManualPauseSurviveARelaunch() {
        var settings = BreakSettings()
        settings.snoozesPerDay = 3
        var rig = Rig(settings)
        let until = rig.now + 3600
        rig.scheduler.restore(day: Rig.utc.startOfDay(for: rig.now), snoozes: 2, skipped: 1, pausedUntil: until,
                              now: rig.now)
        #expect(rig.scheduler.snoozesToday == 2)
        #expect(rig.scheduler.skippedToday == 1)
        #expect(rig.scheduler.snoozesLeft == 1)
        #expect(rig.scheduler.phase == .paused(.manual(until: until)))
        // Kept as the day's local noon, which a time zone change does not move to another date.
        #expect(rig.scheduler.day == Rig.utc.startOfDay(for: rig.now) + 12 * 3600)
    }

    @Test func restoredCountsAreClamped() {
        var rig = Rig()
        rig.scheduler.restore(day: rig.now, snoozes: Int.max, skipped: -5, pausedUntil: nil, now: rig.now)
        #expect(rig.scheduler.snoozesToday == 10_000)
        #expect(rig.scheduler.skippedToday == 0)
        rig.scheduler.restore(day: rig.now, snoozes: 4, skipped: 1_000_000, pausedUntil: nil, now: rig.now)
        #expect(rig.scheduler.snoozesToday == 4)
        #expect(rig.scheduler.skippedToday == 10_000)
    }

    @Test func yesterdaysCountsAndAnEndedPauseAreDropped() {
        var rig = Rig()
        let yesterday = Rig.utc.startOfDay(for: rig.now) - 86_400
        rig.scheduler.restore(day: yesterday, snoozes: 4, skipped: 3, pausedUntil: rig.now - 10, now: rig.now)
        #expect(rig.scheduler.snoozesToday == 0)
        #expect(rig.scheduler.skippedToday == 0)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.manualPauseUntil == nil)
    }
}

/// Round 6 (Isaac 2026-10-01, "the timer isn't fully counting down, or keeps getting reset due to restarts"):
/// reading or watching is not being away, and the countdown survives a relaunch.
@Suite struct BreakAwayTests {
    @Test func awayThresholdDefaultsToFiveMinutes() {
        #expect(BreakSettings().awayThreshold == 300)
    }

    @Test(arguments: [45, 120, 239, 299])
    func readingForUpToFiveMinutesNeverResetsFocus(seconds: Int) {
        // Short of half the interval, where a long enough absence only resets (so a reset would show as 0).
        var rig = Rig()
        rig.run(300)
        let before = rig.scheduler.focusSeconds
        let away = rig.now
        rig.run(seconds, idleSince: away)
        #expect(rig.scheduler.focusSeconds >= before)
        #expect(rig.scheduler.breakNumber == 1)
        // Back at the keyboard: the count carries on from where it held.
        let held = rig.scheduler.focusSeconds
        rig.run(10)
        #expect(rig.scheduler.focusSeconds == held + 10)
    }

    @Test func focusHoldsBetweenTheIdleStopAndTheAwayThreshold() {
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        rig.run(119, idleSince: away)
        #expect(rig.scheduler.focusSeconds == 419)
        rig.run(150, idleSince: away) // idle 120 to 269: no accrual, no reset
        #expect(rig.scheduler.focusSeconds == 419)
        #expect(rig.scheduler.breakNumber == 1)
    }

    @Test func fiveMinutesIdleNeverResetsFocus() {
        // Isaac 2026-10-02: idle with the screen on pauses the count; it does not start over or count as a break
        // until ten minutes (Isaac 2026-10-30, `BreakIdleAwayTests`).
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        rig.run(300, idleSince: away)
        #expect(rig.scheduler.focusSeconds == 419)
        #expect(rig.scheduler.breakNumber == 1)
        var lots = Rig()
        lots.run(700)
        let leftAt = lots.now
        lots.run(9 * 60, idleSince: leftAt)
        #expect(lots.scheduler.focusSeconds == 819)
        #expect(lots.scheduler.breakNumber == 1)
        // Half an hour is time away: a natural break.
        lots.run(21 * 60, idleSince: leftAt)
        #expect(lots.scheduler.focusSeconds == 0)
        #expect(lots.scheduler.breakNumber == 2)
    }

    @Test func aLongBreakStillNeedsFiveMinutesAway() {
        var rig = Rig()
        rig.scheduler.setFocus(600, breakNumber: 4)
        rig.jump(298)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 4)
        rig.jump(299)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 5)
    }

    @Test func aShorterThresholdNeverBeatsTheBreakLength() {
        // 2 minutes configured, but the upcoming long break lasts 3: away must last at least as long as the break.
        var settings = BreakSettings()
        settings.awayThreshold = 120
        var rig = Rig(settings)
        rig.scheduler.setFocus(600, breakNumber: 4)
        rig.jump(178)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 4)
        rig.jump(179)
        rig.run(1)
        #expect(rig.scheduler.breakNumber == 5)
    }

    @Test func aStalledTickShorterThanTheThresholdKeepsFocus() {
        var rig = Rig()
        rig.run(300)
        rig.jump(240)
        rig.run(1)
        #expect(rig.scheduler.focusSeconds == 300)
        rig.jump(300)
        rig.run(1)
        #expect(rig.scheduler.focusSeconds == 0)
    }

    @Test func aShortSleepKeepsFocusAndALongOneResetsIt() {
        var rig = Rig()
        rig.run(300)
        rig.scheduler.sleep(now: rig.now)
        rig.jump(240)
        rig.scheduler.wake(now: rig.now)
        #expect(rig.scheduler.focusSeconds == 300)
        rig.scheduler.sleep(now: rig.now)
        rig.jump(300)
        rig.scheduler.wake(now: rig.now)
        #expect(rig.scheduler.focusSeconds == 0)
    }

    // MARK: Relaunch

    @Test func progressSurvivesARelaunchWithinTheDay() {
        var old = Rig()
        old.run(900)
        let progress = old.scheduler.progress(now: old.now)
        #expect(progress.focusSeconds == 900)
        // Reinstall: back up 20 s later, while Isaac was still reading (idle since before the relaunch).
        var fresh = Rig(now: old.now + 20)
        fresh.scheduler.restore(progress: progress, now: fresh.now)
        #expect(fresh.scheduler.focusSeconds == 900)
        #expect(fresh.scheduler.focusUntilBreak == 300)
        fresh.run(10, idleSince: old.now)
        #expect(fresh.scheduler.focusSeconds == 910)
    }

    @Test func breakNumberMissesAndLastTakenSurvive() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var old = Rig(settings)
        old.runToBreak()
        old.scheduler.skip(now: old.now)
        old.run(400)
        let progress = old.scheduler.progress(now: old.now)
        var fresh = Rig(settings, now: old.now + 30)
        fresh.scheduler.restore(progress: progress, now: fresh.now)
        #expect(fresh.scheduler.breakNumber == 2)
        #expect(fresh.scheduler.consecutiveMisses == 1)
        #expect(fresh.scheduler.lastBreakAt == old.scheduler.lastBreakAt)
        #expect(fresh.scheduler.focusSeconds == old.scheduler.focusSeconds)
    }

    @Test func aLongGapCountsAsBeingAwayThroughTheSameRule() {
        // 5 minutes down with little focus: focus starts over, number stays.
        var old = Rig()
        old.run(300)
        let little = old.scheduler.progress(now: old.now)
        var a = Rig(now: old.now + 300)
        a.scheduler.restore(progress: little, now: a.now)
        #expect(a.scheduler.focusSeconds == 0)
        #expect(a.scheduler.breakNumber == 1)
        // With half the interval or more: it counts as the break.
        var busy = Rig()
        busy.run(700)
        let lots = busy.scheduler.progress(now: busy.now)
        var b = Rig(now: busy.now + 300)
        b.scheduler.restore(progress: lots, now: b.now)
        #expect(b.scheduler.focusSeconds == 0)
        #expect(b.scheduler.breakNumber == 2)
        // Just under the threshold: nothing lost.
        var c = Rig(now: busy.now + 299)
        c.scheduler.restore(progress: lots, now: c.now)
        #expect(c.scheduler.focusSeconds == 700)
        #expect(c.scheduler.breakNumber == 1)
    }

    @Test func aGapOfHalfAnHourAlsoClearsMisses() {
        var settings = BreakSettings()
        settings.enforcement = .casual
        var old = Rig(settings)
        old.runToBreak()
        old.scheduler.skip(now: old.now)
        let progress = old.scheduler.progress(now: old.now)
        #expect(progress.consecutiveMisses == 1)
        var fresh = Rig(settings, now: old.now + 30 * 60)
        fresh.scheduler.restore(progress: progress, now: fresh.now)
        #expect(fresh.scheduler.consecutiveMisses == 0)
    }

    @Test func yesterdaysProgressIsIgnored() {
        var old = Rig()
        old.run(900)
        let progress = old.scheduler.progress(now: old.now)
        var fresh = Rig(now: old.now + 86_400)
        fresh.scheduler.restore(progress: progress, now: fresh.now)
        #expect(fresh.scheduler.focusSeconds == 0)
        #expect(fresh.scheduler.breakNumber == 1)
    }

    @Test func restoredProgressIsClampedAndNeverFromTheFuture() {
        var rig = Rig()
        let bad = BreakProgress(focusSeconds: 1e12, breakNumber: -4, lastTakenAt: rig.now + 99_999,
                                consecutiveMisses: Int.max, savedAt: rig.now + 5_000)
        rig.scheduler.restore(progress: bad, now: rig.now)
        #expect(rig.scheduler.focusSeconds <= BreakScheduler.maxRestoredFocus)
        #expect(rig.scheduler.breakNumber == 1)
        #expect(rig.scheduler.consecutiveMisses <= BreakScheduler.maxRestoredCount)
        #expect(rig.scheduler.lastBreakAt <= rig.now)
    }
}

/// Isaac 2026-10-02: "add a paused state to the timer that has a notif when I've been idle for more than 3 minutes".
/// Idle with the screen on pauses the count (and says so once); input resumes it where it was. Only sleep, a stalled
/// tick or a relaunch gap (time away) starts it over or counts as a break.
@Suite struct BreakIdlePauseTests {
    /// Isaac 2026-11-03: two minutes, when the idle stop holds the count, so a number that stops moving always
    /// comes with the pause sign.
    @Test func idlePauseDefaultsToTwoMinutesWithTheIdleStop() {
        #expect(BreakSettings().idlePause == 120)
        #expect(BreakSettings().idlePause == BreakSettings().idleStop)
    }

    @Test func twoMinutesWithNoInputPausesOnceAndHoldsTheCount() {
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        #expect(rig.run(119, idleSince: away).isEmpty)
        #expect(rig.scheduler.phase == .focusing)
        #expect(!rig.scheduler.isIdlePaused)
        #expect(rig.run(1, idleSince: away) == [.pausedForIdle])
        #expect(rig.scheduler.phase == .paused(.idle))
        #expect(rig.scheduler.isIdlePaused)
        // The idle stop holds focus from the same moment: 300 + 119.
        #expect(rig.scheduler.focusSeconds == 419)
        // The notification is once per absence (and at ten minutes the absence is time away).
        #expect(rig.run(6 * 60, idleSince: away).isEmpty)
        #expect(rig.scheduler.focusSeconds == 419)
        #expect(rig.scheduler.breakNumber == 1)
    }

    @Test func inputResumesTheCountWhereItWas() {
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        rig.run(599, idleSince: away)
        #expect(rig.scheduler.isIdlePaused)
        rig.run(1)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.scheduler.focusSeconds == 420)
        rig.run(9)
        #expect(rig.scheduler.focusSeconds == 429)
    }

    @Test func theCountdownStaysInTheIslandWhileIdlePaused() {
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        rig.run(180, idleSince: away)
        #expect(rig.scheduler.showsLiveCountdown)
        // A call keeps it too, dimmed (stress test 2026-10-30); a manual pause hides it.
        rig.run(1, paused: .meeting)
        #expect(rig.scheduler.showsLiveCountdown)
        rig.scheduler.pause(until: rig.now + 600, now: rig.now)
        rig.run(1)
        #expect(!rig.scheduler.showsLiveCountdown)
    }

    @Test func theIdleTimeIsSetInSettings() {
        var settings = BreakSettings()
        settings.idlePause = 120
        var rig = Rig(settings)
        rig.run(60)
        let away = rig.now
        rig.run(119, idleSince: away)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.run(1, idleSince: away) == [.pausedForIdle])
    }

    /// Isaac 2026-11-03: a longer idle pause keeps the count going until the pause, so the number never sits still
    /// without the pause sign.
    @Test func aLongerIdlePauseKeepsCountingUntilThePause() {
        var settings = BreakSettings()
        settings.idlePause = 300
        var rig = Rig(settings)
        rig.run(60)
        let away = rig.now
        #expect(rig.run(299, idleSince: away).isEmpty)
        #expect(rig.scheduler.focusSeconds == 359)
        #expect(rig.run(1, idleSince: away) == [.pausedForIdle])
        rig.run(60, idleSince: away)
        #expect(rig.scheduler.focusSeconds == 359)
    }

    @Test func idleFromBeforeABreakEndsDoesNotPauseRightAway() {
        // Nobody touches the Mac through the break: the 2 minutes count from when it ended, not from before it.
        var rig = Rig()
        rig.runToBreak()
        let away = rig.now
        rig.run(45, idleSince: away)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.run(119, idleSince: away).isEmpty)
        #expect(rig.scheduler.phase == .focusing)
        #expect(rig.run(1, idleSince: away) == [.pausedForIdle])
    }

    @Test func aBreakOnScreenIsNeverIdlePaused() {
        var rig = Rig()
        rig.runToBreak()
        let away = rig.now
        #expect(rig.run(44, idleSince: away).isEmpty)
        #expect(rig.scheduler.isOnBreak)
    }

    @Test func aCallOrManualPauseWinsOverIdle() {
        var rig = Rig()
        rig.run(300)
        let away = rig.now
        rig.run(600, idleSince: away, paused: .meeting)
        #expect(rig.scheduler.phase == .paused(.meeting))
        var manual = Rig()
        manual.run(300)
        let until = manual.now + 3600
        manual.scheduler.pause(until: until, now: manual.now)
        let quiet = manual.now
        #expect(manual.run(600, idleSince: quiet).isEmpty)
        #expect(manual.scheduler.phase == .paused(.manual(until: until)))
    }

    @Test func sleepWhileIdlePausedStillCountsAsAway() {
        // Idle, then the display sleeps: the time asleep is time away as before.
        var rig = Rig()
        rig.run(700)
        let away = rig.now
        rig.run(200, idleSince: away)
        #expect(rig.scheduler.isIdlePaused)
        rig.scheduler.sleep(now: rig.now)
        rig.jump(600)
        rig.scheduler.wake(now: rig.now)
        #expect(rig.scheduler.breakNumber == 2)
        #expect(rig.scheduler.focusSeconds == 0)
        rig.run(1)
        #expect(rig.scheduler.phase == .focusing)
    }
}

/// Isaac 2026-10-02: a muted call in a browser tab never touched the microphone, so breaks kept counting. A call is
/// now the microphone, the camera, or a calendar meeting with a join link in progress (that last one a setting, on).
@Suite struct CallDetectionTests {
    let now = Date(timeIntervalSince1970: 1_790_000_000)

    func event(_ id: String, start: TimeInterval, length: TimeInterval = 1800, link: Bool = true,
               allDay: Bool = false, declined: Bool = false, others: Bool = true, accepted: Bool = true) -> CalendarItem {
        CalendarItem(id: id, title: id, start: now + start, end: now + start + length, isAllDay: allDay,
                     colorHex: nil,
                     meetingLink: link ? MeetingLink(url: URL(string: "https://meet.google.com/abc-defg-hij")!, provider: .meet) : nil,
                     location: nil, declined: declined, hasOtherAttendees: others, accepted: accepted)
    }

    /// Stress test 2026-10-30: a focus block or a reminder with a link is not a call.
    @Test func onlyAnAcceptedMeetingWithSomeoneElseIsACall() {
        #expect(EventPicker.callInProgress([event("solo", start: -300, others: false)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("maybe", start: -300, accepted: false)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("standup", start: -300)], now: now)?.id == "standup")
    }

    @Test func meetingsLongerThanFourHoursAreNotCalls() {
        #expect(EventPicker.callInProgress([event("workshop", start: -300, length: 4 * 3600)], now: now)?.id == "workshop")
        #expect(EventPicker.callInProgress([event("day", start: -300, length: 4 * 3600 + 60)], now: now) == nil)
    }

    @Test func aMeetingWithALinkInProgressIsACall() {
        #expect(EventPicker.callInProgress([event("standup", start: -300)], now: now)?.id == "standup")
    }

    @Test func notACallBeforeItStartsOrOnceItEnds() {
        #expect(EventPicker.callInProgress([event("later", start: 60)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("done", start: -1800, length: 1800)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("now", start: 0)], now: now)?.id == "now")
    }

    @Test func noLinkAllDayOrDeclinedIsNotACall() {
        #expect(EventPicker.callInProgress([event("lunch", start: -300, link: false)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("offsite", start: -300, allDay: true)], now: now) == nil)
        #expect(EventPicker.callInProgress([event("skipped", start: -300, declined: true)], now: now) == nil)
    }

    @Test func anyOneSignalIsACall() {
        #expect(!CallDetection.isOnCall(microphone: false, camera: false, calendarCall: false, useCalendar: true))
        #expect(CallDetection.isOnCall(microphone: true, camera: false, calendarCall: false, useCalendar: true))
        #expect(CallDetection.isOnCall(microphone: false, camera: true, calendarCall: false, useCalendar: true))
        #expect(CallDetection.isOnCall(microphone: false, camera: false, calendarCall: true, useCalendar: true))
        // The calendar only counts while its setting is on.
        #expect(!CallDetection.isOnCall(microphone: false, camera: false, calendarCall: true, useCalendar: false))
    }
}

/// Isaac 2026-10-02: "pause media when a break starts", and resume it after.
@Suite struct BreakMediaPauseTests {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    let speakers: UInt32 = 42

    @Test func playingMediaPausesAtTheStartAndResumesAtTheEnd() {
        var media = BreakMediaPause()
        #expect(media.breakStarted(isPlaying: true, enabled: true, device: speakers) == .pause)
        #expect(media.pausedForBreak)
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers) == .play)
        #expect(!media.pausedForBreak)
    }

    @Test func nothingPlayingMeansNothingToResume() {
        var media = BreakMediaPause()
        #expect(media.breakStarted(isPlaying: false, enabled: true, device: speakers) == nil)
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers) == nil)
    }

    @Test func turnedOffItLeavesMediaAlone() {
        var media = BreakMediaPause()
        #expect(media.breakStarted(isPlaying: true, enabled: false, device: speakers) == nil)
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers) == nil)
    }

    @Test func aCallThatEndsTheBreakKeepsMediaPaused() {
        var media = BreakMediaPause()
        _ = media.breakStarted(isPlaying: true, enabled: true, device: speakers)
        #expect(media.breakEnded(onCall: true, now: t0, secondsSinceInput: 1, device: speakers) == nil)
        #expect(!media.pausedForBreak)
        // Nor does it come back on the next input.
        #expect(media.tick(now: t0 + 10, secondsSinceInput: 0, device: speakers) == nil)
    }

    @Test func resumesOnlyOnce() {
        var media = BreakMediaPause()
        _ = media.breakStarted(isPlaying: true, enabled: true, device: speakers)
        _ = media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers)
        #expect(media.breakEnded(onCall: false, now: t0, secondsSinceInput: 1, device: speakers) == nil)
        #expect(media.tick(now: t0 + 1, secondsSinceInput: 0, device: speakers) == nil)
    }
}

@Suite struct MicrophoneUseTests {
    @Test func onlyAnotherAppRecordingCounts() {
        let island: Int32 = 100
        #expect(!MicrophoneUse.isRecording([], excluding: island))
        // Music playing, nothing recording.
        #expect(!MicrophoneUse.isRecording([AudioProcessInput(pid: 200, isRunningInput: false)], excluding: island))
        // Island itself never counts.
        #expect(!MicrophoneUse.isRecording([AudioProcessInput(pid: island, isRunningInput: true)], excluding: island))
        #expect(MicrophoneUse.isRecording([AudioProcessInput(pid: 200, isRunningInput: false),
                                           AudioProcessInput(pid: 300, isRunningInput: true)], excluding: island))
    }
}

@Suite struct BreakTextTests {
    private let now = Date(timeIntervalSince1970: 1_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    @Test func lengthsReadInSecondsAndMinutes() {
        #expect(BreakText.duration(45) == "45 secs")
        #expect(BreakText.duration(1) == "1 sec")
        #expect(BreakText.duration(60) == "1 min")
        #expect(BreakText.duration(180) == "3 mins")
        #expect(BreakText.duration(90) == "1 min 30 secs")
        #expect(BreakText.duration(300) == "5 mins")
    }

    @Test func focusTimeReadsInWholeMinutes() {
        #expect(BreakText.focus(0) == "0 mins")
        #expect(BreakText.focus(59) == "0 mins")
        #expect(BreakText.focus(60) == "1 min")
        #expect(BreakText.focus(30 * 60 + 40) == "30 mins")
        #expect(BreakText.focus(3600) == "1 h")
        #expect(BreakText.focus(3600 + 5 * 60) == "1 h 5 mins")
    }

    @Test func theUpcomingBreakNamesItsKindAndLength() {
        #expect(BreakText.upcoming(kind: .short, duration: 45) == "Short · 45 secs")
        #expect(BreakText.upcoming(kind: .long, duration: 180) == "Long · 3 mins")
    }

    @Test func aCompoundBreakLengthUsesTheShortForm() {
        #expect(BreakText.upcoming(kind: .short, duration: 75) == "Short · 1:15")
        #expect(BreakText.upcoming(kind: .long, duration: 90) == "Long · 1:30")
        #expect(BreakText.upcoming(kind: .long, duration: 300 - 15) == "Long · 4:45")
        #expect(BreakText.upcoming(kind: .short, duration: 60) == "Short · 1 min")
    }

    @Test func theTitleFollowsThePhase() {
        #expect(BreakText.title(for: .focusing, now: now, calendar: utc) == "Break starts in")
        #expect(BreakText.title(for: .countdown(until: now + 5), now: now, calendar: utc) == "Break starts in")
        #expect(BreakText.title(for: .waitingForTyping(since: now), now: now, calendar: utc) == "Break is due")
        #expect(BreakText.title(for: .onBreak(kind: .short, endsAt: now + 30), now: now, calendar: utc) == "On a break")
        #expect(BreakText.title(for: .paused(.meeting), now: now, calendar: utc) == "Paused: in a meeting")
        #expect(BreakText.title(for: .paused(.fullScreen), now: now, calendar: utc) == "Paused: full screen app")
        #expect(BreakText.title(for: .paused(.recording), now: now, calendar: utc) == "Paused: recording the screen")
        #expect(BreakText.title(for: .paused(.idle), now: now, calendar: utc) == "Paused: idle")
    }

    @Test func aManualPauseNamesWhatIsLeft() {
        func title(_ seconds: TimeInterval) -> String {
            BreakText.title(for: .paused(.manual(until: now + seconds)), now: now, calendar: utc)
        }
        #expect(title(30 * 60) == "Paused for 30 min")
        #expect(title(29 * 60 + 10) == "Paused for 30 min")
        #expect(title(3600) == "Paused for 1 h")
        #expect(title(3600 + 5 * 60) == "Paused for 1 h 5 min")
    }

    @Test func pausingUntilTomorrowSaysUntilFive() {
        let morning = BreakScheduler.morningAfter(now, calendar: utc)
        #expect(BreakText.title(for: .paused(.manual(until: morning)), now: now, calendar: utc) == "Paused until 5:00")
    }
}

/// Debug breaks (`island://debug?breaks=now&seconds=8`) must never touch Isaac's real schedule.
@Suite struct PracticeBreakTests {
    @Test func aPracticeBreakThatEndsLeavesTheScheduleAsItWas() {
        var rig = Rig()
        rig.run(300)
        let before = (rig.scheduler.focusSeconds, rig.scheduler.breakNumber, rig.scheduler.lastBreakAt)
        rig.scheduler.startNow(now: rig.now, duration: 8, practice: true)
        let events = rig.run(9)
        #expect(events.contains(.breakEnded(taken: true)))
        #expect(rig.scheduler.breakNumber == before.1)
        #expect(rig.scheduler.lastBreakAt == before.2)
        #expect(rig.scheduler.focusSeconds >= before.0)
        #expect(rig.scheduler.phase == .focusing)
    }

    @Test func aSkippedOrSnoozedPracticeBreakCountsNothing() {
        var rig = Rig(BreakSettings(enforcement: .casual))
        rig.run(300)
        let number = rig.scheduler.breakNumber
        rig.scheduler.startNow(now: rig.now, duration: 8, practice: true)
        rig.scheduler.skip(now: rig.now)
        #expect(rig.scheduler.skippedToday == 0)
        #expect(rig.scheduler.consecutiveMisses == 0)
        #expect(rig.scheduler.breakNumber == number)
        rig.scheduler.startNow(now: rig.now, duration: 8, practice: true)
        _ = rig.scheduler.postpone(60, now: rig.now)
        #expect(rig.scheduler.snoozesToday == 0)
        #expect(rig.scheduler.breakNumber == number)
    }

    @Test func aRealBreakStartedByHandStillCounts() {
        var rig = Rig()
        rig.run(300)
        let number = rig.scheduler.breakNumber
        rig.scheduler.startNow(now: rig.now, duration: 8)
        rig.run(9)
        #expect(rig.scheduler.breakNumber == number + 1)
    }
}
