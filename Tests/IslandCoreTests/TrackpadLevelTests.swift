import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad level") struct TrackpadLevelTests {
    @Test func endsHitExactlyZeroAndOne() {
        #expect(TrackpadLevel.mapped(y: 0.04) == 0)
        #expect(TrackpadLevel.mapped(y: 0.96) == 1)
        #expect(TrackpadLevel.mapped(y: 0) == 0)
        #expect(TrackpadLevel.mapped(y: 1) == 1)
    }

    @Test func midpointIsHalf() {
        let level = TrackpadLevel.mapped(y: 0.5)
        #expect(level != nil && abs(level! - 0.5) < 1e-12)
    }

    @Test func deadBandsClamp() {
        #expect(TrackpadLevel.mapped(y: 0.02) == 0)
        #expect(TrackpadLevel.mapped(y: -0.1) == 0)
        #expect(TrackpadLevel.mapped(y: 0.98) == 1)
        #expect(TrackpadLevel.mapped(y: 1.2) == 1)
    }

    @Test func mappingIsMonotonic() {
        var previous = 0.0
        var y = -0.1
        while y <= 1.1 {
            let level = TrackpadLevel.mapped(y: y) ?? -1
            #expect(level >= previous)
            previous = level
            y += 0.001
        }
    }

    @Test func nonFiniteIsIgnored() {
        #expect(TrackpadLevel.mapped(y: .nan) == nil)
        #expect(TrackpadLevel.mapped(y: .infinity) == nil)
        #expect(TrackpadLevel.mapped(y: -.infinity) == nil)
        var slide = TrackpadSlideLevel(start: 0.5)
        slide.follow(y: .nan, at: 1)
        #expect(slide.level(at: 2) == nil)
        slide.follow(y: 0.5, at: .nan)
        #expect(slide.level(at: 2) == nil)
    }

    @Test func easeStartsAtTheSystemLevelAndFinishesAtTheFinger() {
        var slide = TrackpadSlideLevel(start: 0.8)
        slide.follow(y: 0.04, at: 10)
        #expect(slide.level(at: 10) == 0.8)
        #expect(abs((slide.level(at: 10.075) ?? -1) - 0.4) < 1e-9)
        #expect(slide.level(at: 10.15) == 0)
        #expect(slide.level(at: 11) == 0)
        #expect(!slide.isSettled(at: 10.1))
        #expect(slide.isSettled(at: 10.15))
    }

    @Test func easeIsMonotonic() {
        var slide = TrackpadSlideLevel(start: 0.2)
        slide.follow(y: 0.96, at: 5)
        var previous = 0.2
        var t = 5.0
        while t <= 5.2 {
            let level = slide.level(at: t) ?? -1
            #expect(level >= previous)
            #expect(level <= 1)
            previous = level
            t += 0.005
        }
    }

    @Test func targetFollowsTheFingerDuringTheEase() {
        var slide = TrackpadSlideLevel(start: 0)
        slide.follow(y: 0.96, at: 0)
        slide.follow(y: 0.5, at: 0.05)
        #expect(abs((slide.target ?? -1) - 0.5) < 1e-12)
        #expect(abs((slide.level(at: 0.15) ?? -1) - 0.5) < 1e-9)
    }

    @Test func noLevelBeforeTheFirstFollow() {
        let slide = TrackpadSlideLevel(start: 0.5)
        #expect(slide.level(at: 0) == nil)
        #expect(slide.target == nil)
        #expect(!slide.isSettled(at: 0))
    }

    @Test func badStartReadsAsZero() {
        #expect(TrackpadSlideLevel(start: .nan).start == 0)
        #expect(TrackpadSlideLevel(start: 3).start == 1)
        #expect(TrackpadSlideLevel(start: -2).start == 0)
    }

    @Test func nonFiniteTimeGivesTheTarget() {
        var slide = TrackpadSlideLevel(start: 0.8)
        slide.follow(y: 0.04, at: 1)
        #expect(slide.level(at: .nan) == 0)
    }

    @Test func unmuteOnlyWhenRising() {
        #expect(TrackpadLevel.shouldUnmute(from: 0, to: 0.1))
        #expect(!TrackpadLevel.shouldUnmute(from: 0.5, to: 0.4))
        #expect(!TrackpadLevel.shouldUnmute(from: 0.2, to: 0))
        #expect(!TrackpadLevel.shouldUnmute(from: 0.2, to: 0.2))
    }
}
