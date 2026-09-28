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
}
