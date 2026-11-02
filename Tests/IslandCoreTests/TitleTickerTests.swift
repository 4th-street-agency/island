import Testing
@testable import IslandCore

/// Round 5 (Isaac 2026-10-01, long notification titles): a title wider than its slot either scrolls like a ticker
/// (static 1.5 s, slide at 30 pt/s to the end, hold 1 s, fade out and back in at the start, repeat) or collapses to
/// its symbol. These are the pure timing and choice rules; the view only draws what they return.
@Suite struct TitleTickerTests {
    // A 300 pt title in a 100 pt slot: 200 pt to travel, 200 / 30 = 6.667 s of sliding.
    let text = 300.0, slot = 100.0

    @Test func overflowIsHowMuchTextIsPastTheFrame() {
        #expect(TitleTicker.overflow(textWidth: 300, frameWidth: 100) == 200)
        #expect(TitleTicker.overflow(textWidth: 100, frameWidth: 300) == 0)
        #expect(TitleTicker.overflow(textWidth: 100, frameWidth: 100) == 0)
    }

    @Test func aTitleThatFitsNeverScrolls() {
        #expect(!TitleTicker.needsScrolling(textWidth: 100, frameWidth: 100))
        // Sub-point layout rounding is not overflow.
        #expect(!TitleTicker.needsScrolling(textWidth: 100.4, frameWidth: 100))
        #expect(TitleTicker.needsScrolling(textWidth: 101, frameWidth: 100))
        #expect(TitleTicker.needsScrolling(textWidth: 300, frameWidth: 100))
        // Nothing measured yet.
        #expect(!TitleTicker.needsScrolling(textWidth: 0, frameWidth: 0))
        for t in stride(from: 0.0, to: 20, by: 0.7) {
            let f = TitleTicker.frame(elapsed: t, textWidth: 100, frameWidth: 100)
            #expect(f.offset == 0 && f.opacity == 1)
        }
    }

    @Test func cycleIsHoldTravelHoldAndTwoFades() {
        // 1.5 + 200/30 + 1 + 0.2 + 0.2
        #expect(abs(TitleTicker.cycleLength(textWidth: text, frameWidth: slot) - (1.5 + 200.0 / 30 + 1 + 0.4)) < 1e-9)
        #expect(TitleTicker.cycleLength(textWidth: 100, frameWidth: 100) == 0)
    }

    @Test func startsStaticForOneAndAHalfSeconds() {
        for t in [0.0, 0.5, 1.0, 1.5] {
            let f = TitleTicker.frame(elapsed: t, textWidth: text, frameWidth: slot)
            #expect(f.offset == 0 && f.opacity == 1)
        }
    }

    @Test func slidesLeftAtThirtyPointsPerSecond() {
        let a = TitleTicker.frame(elapsed: 1.5 + 1, textWidth: text, frameWidth: slot)
        let b = TitleTicker.frame(elapsed: 1.5 + 3, textWidth: text, frameWidth: slot)
        #expect(abs(a.offset - 30) < 1e-9)
        #expect(abs(b.offset - 90) < 1e-9)
        #expect(a.opacity == 1 && b.opacity == 1)
    }

    @Test func stopsWhenTheEndOfTheTextIsVisibleAndHoldsForASecond() {
        let travelEnd = 1.5 + 200.0 / 30
        for dt in [0.0, 0.3, 0.95] {
            let f = TitleTicker.frame(elapsed: travelEnd + dt, textWidth: text, frameWidth: slot)
            #expect(abs(f.offset - 200) < 1e-9)
            #expect(f.opacity == 1)
        }
    }

    @Test func fadesOutThenBackInAtTheStart() {
        let holdEnd = 1.5 + 200.0 / 30 + 1
        let outMid = TitleTicker.frame(elapsed: holdEnd + 0.1, textWidth: text, frameWidth: slot)
        #expect(abs(outMid.offset - 200) < 1e-9)
        #expect(abs(outMid.opacity - 0.5) < 1e-9)
        let invisible = TitleTicker.frame(elapsed: holdEnd + 0.2, textWidth: text, frameWidth: slot)
        #expect(invisible.opacity < 1e-6)
        let inMid = TitleTicker.frame(elapsed: holdEnd + 0.3, textWidth: text, frameWidth: slot)
        #expect(inMid.offset == 0)
        #expect(abs(inMid.opacity - 0.5) < 1e-9)
    }

    @Test func repeatsAfterOneCycle() {
        let cycle = TitleTicker.cycleLength(textWidth: text, frameWidth: slot)
        let first = TitleTicker.frame(elapsed: 4, textWidth: text, frameWidth: slot)
        let third = TitleTicker.frame(elapsed: 4 + 2 * cycle, textWidth: text, frameWidth: slot)
        #expect(abs(first.offset - third.offset) < 1e-6)
        #expect(abs(first.opacity - third.opacity) < 1e-6)
        let atCycle = TitleTicker.frame(elapsed: cycle, textWidth: text, frameWidth: slot)
        #expect(atCycle.offset == 0 && atCycle.opacity == 1)
    }

    @Test func offsetNeverLeavesTheTextAndNegativeTimeIsTheStart() {
        for t in stride(from: -2.0, to: 40, by: 0.13) {
            let f = TitleTicker.frame(elapsed: t, textWidth: text, frameWidth: slot)
            #expect(f.offset >= 0 && f.offset <= 200)
            #expect(f.opacity >= 0 && f.opacity <= 1)
        }
        #expect(TitleTicker.frame(elapsed: -5, textWidth: text, frameWidth: slot).offset == 0)
    }

    @Test func edgeFadesAppearOnlyWhereTextIsHidden() {
        // Resting at the start: nothing hidden on the left, the rest of the title hidden on the right.
        let start = TitleTicker.edgeFade(offset: 0, overflow: 200)
        #expect(start.leading == 0 && start.trailing == 1)
        // Mid slide: both edges.
        let mid = TitleTicker.edgeFade(offset: 100, overflow: 200)
        #expect(mid.leading == 1 && mid.trailing == 1)
        // At the end: the start is hidden on the left, nothing on the right.
        let end = TitleTicker.edgeFade(offset: 200, overflow: 200)
        #expect(end.leading == 1 && end.trailing == 0)
        // Ramps over the 8 pt fade width.
        #expect(TitleTicker.edgeFade(offset: 4, overflow: 200).leading == 0.5)
        #expect(TitleTicker.edgeFade(offset: 196, overflow: 200).trailing == 0.5)
        // A title that fits has no fades.
        let fits = TitleTicker.edgeFade(offset: 0, overflow: 0)
        #expect(fits.leading == 0 && fits.trailing == 0)
    }

    @Test func settingParsesAndDefaultsToScroll() {
        #expect(LongTitleMode(pref: "scroll") == .scroll)
        #expect(LongTitleMode(pref: "icon") == .icon)
        #expect(LongTitleMode(pref: "") == .scroll)
        #expect(LongTitleMode(pref: "nonsense") == .scroll)
        #expect(LongTitleMode.scroll.rawValue == "scroll" && LongTitleMode.icon.rawValue == "icon")
    }

    @Test func reduceMotionBehavesLikeIconMode() {
        #expect(LongTitleMode.scroll.behavior(reduceMotion: false, canHide: true) == .scroll)
        #expect(LongTitleMode.scroll.behavior(reduceMotion: true, canHide: true) == .hide)
        #expect(LongTitleMode.icon.behavior(reduceMotion: false, canHide: true) == .hide)
        #expect(LongTitleMode.icon.behavior(reduceMotion: true, canHide: true) == .hide)
    }

    @Test func aTitleWithNothingToStandInForItIsClippedNotRemoved() {
        // No symbol beside the title: hiding it would leave the ear empty.
        #expect(LongTitleMode.icon.behavior(reduceMotion: false, canHide: false) == .clip)
        #expect(LongTitleMode.scroll.behavior(reduceMotion: true, canHide: false) == .clip)
        #expect(LongTitleMode.scroll.behavior(reduceMotion: false, canHide: false) == .scroll)
    }

    /// Stress test (2026-10-30): a compact title (a meeting countdown) scrolled for the whole meeting window. It now
    /// scrolls two cycles per appearance and rests at the start; peeks keep scrolling (no limit).
    @Test func aLimitedTickerRestsAtTheStartAfterItsCycles() {
        let cycle = TitleTicker.cycleLength(textWidth: text, frameWidth: slot)
        #expect(TitleTicker.scrollingTime(cycles: 2, textWidth: text, frameWidth: slot) == 2 * cycle)
        #expect(TitleTicker.scrollingTime(cycles: nil, textWidth: text, frameWidth: slot) == nil)
        // Mid slide in the second cycle it still moves.
        let moving = TitleTicker.frame(elapsed: cycle + 3, textWidth: text, frameWidth: slot, cycles: 2)
        #expect(moving.offset > 0)
        for t in [2 * cycle, 2 * cycle + 3, 10 * cycle] {
            let f = TitleTicker.frame(elapsed: t, textWidth: text, frameWidth: slot, cycles: 2)
            #expect(f.offset == 0 && f.opacity == 1, "\(t)")
        }
        // Without a limit the third cycle slides as before.
        #expect(TitleTicker.frame(elapsed: 2 * cycle + 3, textWidth: text, frameWidth: slot).offset > 0)
    }
}
