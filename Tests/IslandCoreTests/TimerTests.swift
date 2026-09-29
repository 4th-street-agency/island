import Foundation
import Testing
@testable import IslandCore

@Suite struct TimerTests {
    let t0 = Date(timeIntervalSince1970: 1_000)

    @Test func countdown() {
        let timer = CountdownTimer(startedAt: t0, duration: 300)
        #expect(timer.endsAt == t0 + 300)
        #expect(timer.remaining(at: t0 + 60) == 240)
        #expect(timer.progress(at: t0 + 150) == 0.5)
        #expect(!timer.isFinished(at: t0 + 299))
        #expect(timer.isFinished(at: t0 + 300))
        #expect(timer.remaining(at: t0 + 400) == 0)
    }

    @Test func keepAwakeDurations() {
        #expect(KeepAwakeDuration.fifteenMinutes.seconds == 900)
        #expect(KeepAwakeDuration.twoHours.seconds == 7200)
        #expect(KeepAwakeDuration.untilStopped.seconds == nil)
        #expect(KeepAwakeDuration.untilStopped.title == "Until I stop it")
    }

    // MARK: Pause, resume, extend

    @Test func pausingFreezesRemaining() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.pause(at: t0 + 100)
        #expect(timer.isPaused)
        #expect(timer.remaining(at: t0 + 100) == 200)
        #expect(timer.remaining(at: t0 + 5_000) == 200)
        #expect(!timer.isFinished(at: t0 + 5_000))
        #expect(timer.endsAt == nil)
        #expect(abs(timer.progress(at: t0 + 5_000) - 1.0 / 3.0) < 1e-9)
    }

    @Test func resumingContinuesFromTheFrozenTime() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.pause(at: t0 + 100)
        timer.resume(at: t0 + 1_000)
        #expect(!timer.isPaused)
        #expect(timer.remaining(at: t0 + 1_000) == 200)
        #expect(timer.remaining(at: t0 + 1_050) == 150)
        #expect(timer.endsAt == t0 + 1_200)
        #expect(timer.progress(at: t0 + 1_050) == 0.5)
    }

    @Test func pauseThenResumeThenFinish() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.pause(at: t0 + 250)
        timer.resume(at: t0 + 600)
        #expect(!timer.isFinished(at: t0 + 649))
        #expect(timer.isFinished(at: t0 + 650))
        #expect(timer.remaining(at: t0 + 700) == 0)
        #expect(timer.progress(at: t0 + 700) == 1)
    }

    @Test func pausingAndResumingTwiceIsHarmless() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.resume(at: t0 + 10)
        #expect(timer.remaining(at: t0 + 100) == 200)
        timer.pause(at: t0 + 100)
        timer.pause(at: t0 + 200)
        #expect(timer.remaining(at: t0 + 300) == 200)
    }

    @Test func extendingAddsTimeWhileRunning() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.extend(by: 300)
        #expect(timer.remaining(at: t0 + 100) == 500)
        #expect(timer.endsAt == t0 + 600)
        #expect(timer.duration == 600)
        #expect(!timer.isFinished(at: t0 + 599))
        #expect(timer.isFinished(at: t0 + 600))
    }

    @Test func extendingAddsTimeWhilePaused() {
        var timer = CountdownTimer(startedAt: t0, duration: 300)
        timer.pause(at: t0 + 100)
        timer.extend(by: 300)
        #expect(timer.isPaused)
        #expect(timer.remaining(at: t0 + 9_999) == 500)
        timer.resume(at: t0 + 1_000)
        #expect(timer.remaining(at: t0 + 1_100) == 400)
        #expect(timer.isFinished(at: t0 + 1_500))
    }

    @Test func readoutTextForTheDial() {
        #expect(ClockText.format(25 * 60) == "25:00")
        #expect(ClockText.format(5 * 60) == "5:00")
        #expect(ClockText.format(60 * 60) == "1:00:00")
    }
}

@Suite struct TimerDialTests {
    @Test func minuteAtX() {
        // 60 cells of 10 pt across a 600 pt ruler; a drag snaps to the cell it is in.
        #expect(TimerDial.minute(atX: 0, width: 600) == 1)
        #expect(TimerDial.minute(atX: 9.9, width: 600) == 1)
        #expect(TimerDial.minute(atX: 10, width: 600) == 2)
        #expect(TimerDial.minute(atX: 245, width: 600) == 25)
        #expect(TimerDial.minute(atX: 599, width: 600) == 60)
    }

    @Test func minuteClampsOutsideTheRuler() {
        #expect(TimerDial.minute(atX: -40, width: 600) == 1)
        #expect(TimerDial.minute(atX: 900, width: 600) == 60)
        #expect(TimerDial.minute(atX: 100, width: 0) == 1)
    }

    @Test func tickCenterRoundTripsThroughMinute() {
        for minute in 1...60 {
            #expect(TimerDial.minute(atX: TimerDial.centerX(ofMinute: minute, width: 540), width: 540) == minute)
        }
    }

    @Test func minutesCrossedGoingUp() {
        #expect(TimerDial.minutesCrossed(from: 5, to: 8) == [6, 7, 8])
        #expect(TimerDial.minutesCrossed(from: 5, to: 6) == [6])
    }

    @Test func minutesCrossedGoingDown() {
        #expect(TimerDial.minutesCrossed(from: 8, to: 5) == [7, 6, 5])
    }

    @Test func nothingCrossedWhenUnchanged() {
        #expect(TimerDial.minutesCrossed(from: 25, to: 25).isEmpty)
    }

    @Test func scrollingAccumulatesWholeMinutes() {
        var step = TimerDial.scrollStep(accumulated: 0, delta: 7, pointsPerMinute: 4)
        #expect(step.minutes == 1)
        #expect(step.remainder == 3)
        step = TimerDial.scrollStep(accumulated: step.remainder, delta: 2, pointsPerMinute: 4)
        #expect(step.minutes == 1)
        #expect(step.remainder == 1)
        step = TimerDial.scrollStep(accumulated: 0, delta: -9, pointsPerMinute: 4)
        #expect(step.minutes == -2)
        #expect(step.remainder == -1)
    }

    @Test func litMinutesFollowTheRemainingTime() {
        #expect(TimerDial.litMinutes(remaining: 25 * 60) == 25)
        #expect(TimerDial.litMinutes(remaining: 24 * 60 + 1) == 25)
        #expect(TimerDial.litMinutes(remaining: 0) == 0)
        #expect(TimerDial.litMinutes(remaining: 90 * 60) == 60)
    }

    @Test func timerTabIsSecond() {
        #expect(PanelTab.allCases == [.media, .timer, .calendar, .agents, .tray, .clipboard])
        #expect(ActivityKind.timer.tab == .timer)
    }
}
