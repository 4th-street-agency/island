import Foundation
import Testing
@testable import IslandCore

@Suite struct GlanceTests {
    @Test func cpuPercentIsBusyTicksOverAllTicks() {
        let before = CPUTicks(user: 100, system: 50, idle: 800, nice: 50)
        let after = CPUTicks(user: 160, system: 80, idle: 860, nice: 50)
        // busy 90, idle 60, total 150
        #expect(CPUUsage.percent(from: before, to: after) == 60)
    }

    @Test func niceTicksCountAsBusy() {
        let before = CPUTicks(user: 0, system: 0, idle: 0, nice: 0)
        let after = CPUTicks(user: 0, system: 0, idle: 50, nice: 50)
        #expect(CPUUsage.percent(from: before, to: after) == 50)
    }

    @Test func noElapsedTicksReadsAsZeroNotNaN() {
        let same = CPUTicks(user: 10, system: 10, idle: 10, nice: 0)
        #expect(CPUUsage.percent(from: same, to: same) == 0)
    }

    @Test func aCounterThatWentBackwardsIsClampedInsteadOfCrashing() {
        let before = CPUTicks(user: 500, system: 500, idle: 500, nice: 0)
        let after = CPUTicks(user: 10, system: 10, idle: 600, nice: 0)
        let percent = CPUUsage.percent(from: before, to: after)
        #expect(percent >= 0 && percent <= 100)
    }

    @Test func memoryUsedIsAppPlusWiredPlusCompressed() {
        // app = internal - purgeable = 900 - 100 = 800 pages
        let pages = MemoryUsage.usedPages(internal: 900, purgeable: 100, wired: 300, compressed: 200)
        #expect(pages == 1300)
        #expect(MemoryUsage.usedBytes(internal: 900, purgeable: 100, wired: 300, compressed: 200, pageSize: 16384) == 1300 * 16384)
    }

    @Test func purgeableLargerThanInternalDoesNotGoNegative() {
        #expect(MemoryUsage.usedPages(internal: 10, purgeable: 50, wired: 5, compressed: 5) == 10)
    }

    @Test func memoryFractionIsClampedToTheBar() {
        #expect(MemoryUsage.fraction(used: 8, total: 16) == 0.5)
        #expect(MemoryUsage.fraction(used: 20, total: 16) == 1)
        #expect(MemoryUsage.fraction(used: 1, total: 0) == 0)
    }

    @Test func gigabytesUseOneDecimalAndBinaryUnits() {
        let gib = UInt64(1024 * 1024 * 1024)
        #expect(MemoryUsage.gigabytes(14 * gib) == "14.0 GB")
        #expect(MemoryUsage.gigabytes(gib * 3 / 2) == "1.5 GB")
        #expect(MemoryUsage.gigabytes(0) == "0.0 GB")
    }

    @Test func keepAwakeStateText() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(GlanceText.keepAwake(on: false, until: nil, now: now) == "Off")
        #expect(GlanceText.keepAwake(on: true, until: nil, now: now) == "Until stopped")
        #expect(GlanceText.keepAwake(on: true, until: now.addingTimeInterval(42 * 60 - 20), now: now) == "42 min left")
        #expect(GlanceText.keepAwake(on: true, until: now.addingTimeInterval(20), now: now) == "1 min left")
        #expect(GlanceText.keepAwake(on: true, until: now.addingTimeInterval(3600 + 12 * 60), now: now) == "1 hr 12 min left")
        #expect(GlanceText.keepAwake(on: true, until: now.addingTimeInterval(2 * 3600), now: now) == "2 hr left")
    }

    @Test func upNextIsMinutesAwayWithinTheHourAndClockTimeBeyond() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        #expect(GlanceText.upNext(start: now.addingTimeInterval(18 * 60), now: now) == "in 18 min")
        #expect(GlanceText.upNext(start: now.addingTimeInterval(-5), now: now) == "Now")
        let later = now.addingTimeInterval(3 * 3600)
        #expect(GlanceText.upNext(start: later, now: now) == later.formatted(date: .omitted, time: .shortened))
    }
}
