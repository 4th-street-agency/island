import Foundation
import Testing
@testable import IslandCore

/// Round 8 (Isaac 2026-10-01): breaks use a steaming cup ("the eye feels intense"), keep awake a sun, so the two
/// never look alike.
@Suite struct IslandSymbolsTests {
    @Test func breaksAreASteamingCup() {
        #expect(IslandSymbols.screenBreak == "cup.and.heat.waves.fill")
    }

    @Test func keepAwakeIsASunFilledWhileOn() {
        #expect(IslandSymbols.keepAwake(on: false) == "sun.max")
        #expect(IslandSymbols.keepAwake(on: true) == "sun.max.fill")
    }

    @Test func breaksAndKeepAwakeNeverShareASymbol() {
        for on in [false, true] {
            #expect(!IslandSymbols.keepAwake(on: on).hasPrefix("cup"))
        }
        #expect(!IslandSymbols.screenBreak.hasPrefix("sun"))
    }
}

/// Round 8: the break screen shows the time and date at its top, so Isaac knows what time it is mid-break.
@Suite struct BreakClockTests {
    let us = Locale(identifier: "en_US")
    let chicago = TimeZone(identifier: "America/Chicago")!

    func date(_ hour: Int, _ minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = chicago
        return calendar.date(from: DateComponents(year: 2026, month: 10, day: 1, hour: hour, minute: minute))!
    }

    @Test func clockIsTheLocaleShortTime() {
        let text = BreakText.clock(date(10, 42), locale: us, timeZone: chicago)
        // ICU puts a narrow no-break space before the AM/PM marker.
        #expect(text.replacingOccurrences(of: "\u{202F}", with: " ") == "10:42 AM")
        #expect(BreakText.clock(date(15, 5), locale: us, timeZone: chicago).hasPrefix("3:05"))
        #expect(BreakText.clock(date(15, 5), locale: Locale(identifier: "en_GB"), timeZone: chicago) == "15:05")
    }

    @Test func dateLineIsWeekdayMonthAndDay() {
        #expect(BreakText.clockDate(date(10, 42), locale: us, timeZone: chicago) == "Thursday, October 1")
    }
}
