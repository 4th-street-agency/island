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

    @Test func timerPageHasNoTabBarIcon() {
        #expect(PanelTab.allCases == [.media, .timer, .calendar, .agents, .tray, .clipboard])
        #expect(PanelTab.tabBarCases == [.media, .calendar, .agents, .tray, .clipboard])
        #expect(ActivityKind.timer.tab == .timer)
    }
}

@Suite struct TimerBumpTests {
    @Test func atRestEveryTickIsTheBaseHeight() {
        for distance in stride(from: -30.0, through: 30.0, by: 1.5) {
            #expect(TimerBump.height(base: 10, full: 30, amount: 0, distance: distance) == 10)
        }
    }

    @Test func theTickUnderTheMarkerReachesFullHeight() {
        #expect(TimerBump.height(base: 10, full: 30, amount: 1, distance: 0) == 30)
    }

    @Test func theBumpIsSymmetric() {
        for distance in stride(from: 0.0, through: 20.0, by: 0.5) {
            let right = TimerBump.height(base: 10, full: 30, amount: 0.8, distance: distance)
            let left = TimerBump.height(base: 10, full: 30, amount: 0.8, distance: -distance)
            #expect(right == left)
        }
    }

    @Test func heightFallsAwayWithDistance() {
        var previous = TimerBump.height(base: 10, full: 30, amount: 1, distance: 0)
        for distance in 1...12 {
            let height = TimerBump.height(base: 10, full: 30, amount: 1, distance: Double(distance))
            #expect(height < previous)
            #expect(height > 10)
            previous = height
        }
    }

    @Test func farTicksStayAtTheBase() {
        #expect(TimerBump.height(base: 10, full: 30, amount: 1, distance: 30) - 10 < 0.001)
        // Two sigma out is already down to a seventh of the bump.
        let twoSigma = TimerBump.height(base: 10, full: 30, amount: 1, distance: 2 * TimerBump.sigma)
        #expect(twoSigma - 10 < 20 * 0.14)
    }

    @Test func aFractionalDistanceGlidesBetweenTheNeighbours() {
        let onTick = TimerBump.height(base: 10, full: 30, amount: 1, distance: 0)
        let between = TimerBump.height(base: 10, full: 30, amount: 1, distance: 0.5)
        let next = TimerBump.height(base: 10, full: 30, amount: 1, distance: 1)
        #expect(between < onTick && between > next)
    }

    @Test func theAmountScalesTheBumpAndIsClamped() {
        #expect(abs(TimerBump.height(base: 10, full: 30, amount: 0.5, distance: 0) - 20) < 1e-9)
        // A spring can overshoot; the bump never goes past full height or below the base.
        #expect(TimerBump.height(base: 10, full: 30, amount: 1.3, distance: 0) == 30)
        #expect(TimerBump.height(base: 10, full: 30, amount: -0.2, distance: 0) == 10)
    }

    @Test func theTallestTickIsTheSelectedMinute() {
        for selected in [1, 5, 20, 55, 60] {
            let heights = TimerDial.minutes.map {
                TimerBump.height(base: 10, full: 30, amount: 1, tick: $0, center: Double(selected))
            }
            let tallest = heights.enumerated().max { $0.element < $1.element }!.offset + 1
            #expect(tallest == selected)
            #expect(heights[selected - 1] == 30)
        }
    }

    @Test func theBumpIsSymmetricAroundTheSelectedMinute() {
        for selected in [20, 30] {
            for offset in 1...10 {
                let below = TimerBump.height(base: 10, full: 30, amount: 1, tick: selected - offset, center: Double(selected))
                let above = TimerBump.height(base: 10, full: 30, amount: 1, tick: selected + offset, center: Double(selected))
                #expect(below == above)
            }
        }
    }

    @Test func atTheEdgesTheBumpClipsInsteadOfShifting() {
        // At minute 1 there is nothing below it; the right side still tapers exactly as it does mid dial.
        let first = TimerBump.height(base: 10, full: 30, amount: 1, tick: 1, center: 1)
        let second = TimerBump.height(base: 10, full: 30, amount: 1, tick: 2, center: 1)
        let mid = TimerBump.height(base: 10, full: 30, amount: 1, tick: 31, center: 30)
        #expect(first == 30)
        #expect(second == mid)
        let last = TimerBump.height(base: 10, full: 30, amount: 1, tick: 60, center: 60)
        let beforeLast = TimerBump.height(base: 10, full: 30, amount: 1, tick: 59, center: 60)
        #expect(last == 30 && beforeLast == mid)
    }
}
