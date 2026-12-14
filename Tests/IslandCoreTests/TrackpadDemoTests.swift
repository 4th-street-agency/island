import Testing
@testable import IslandCore

@Suite("Trackpad demo")
struct TrackpadDemoTests {
    private func options(volume: Bool = true, brightness: Bool = true, play: Bool = false, mute: Bool = false,
                         edgeWidth: Double = 0.08) -> TrackpadOptions {
        TrackpadOptions(volume: volume, brightness: brightness, tapPlayPause: play, tapMute: mute,
                        sensitivity: 1, edgeWidth: edgeWidth)
    }

    @Test func movesFollowTheEnabledZonesInOrder() {
        #expect(TrackpadDemoScript(options: .defaults).moves == [.slide(.right), .slide(.left)])
        #expect(TrackpadDemoScript(options: options(play: true, mute: true)).moves
                == [.slide(.right), .slide(.left), .press(.topLeft), .press(.topRight)])
        let none = TrackpadDemoScript(options: options(volume: false, brightness: false))
        #expect(none.moves.isEmpty)
        #expect(none.cycle == 0)
        #expect(none.frame(at: 1).visible == false)
    }

    @Test func cycleIsTheSumOfItsMoves() {
        #expect(abs(TrackpadDemoScript(options: .defaults).cycle - 3.9) < 1e-9)
    }

    @Test func pressComesBeforeTheSlide() {
        let script = TrackpadDemoScript(options: .defaults)
        let early = script.frame(at: 0.2)
        #expect(abs(early.x - 0.96) < 1e-9)
        #expect(abs(early.y - 0.3) < 1e-9)
        #expect(!early.armed)
        #expect(abs(early.press - 0.2 / 0.45) < 1e-9)
        let mid = script.frame(at: 0.9)
        #expect(mid.armed)
        #expect(abs(mid.y - 0.5) < 1e-9)
    }

    @Test func edgeWidthMovesTheFinger() {
        let script = TrackpadDemoScript(options: options(edgeWidth: 0.15))
        #expect(abs(script.frame(at: 0.2).x - 0.925) < 1e-9)
    }

    @Test func cornerPressStaysStill() {
        let script = TrackpadDemoScript(options: options(volume: false, brightness: false, play: true))
        var t = 0.0
        while t < script.cycle {
            let frame = script.frame(at: t)
            #expect(abs(frame.x - 0.06) < 1e-9)
            #expect(abs(frame.y - 0.94) < 1e-9)
            t += 0.05
        }
    }

    @Test func timeWraps() {
        let script = TrackpadDemoScript(options: options(play: true, mute: true))
        #expect(script.frame(at: script.cycle) == script.frame(at: 0))
        for t in [0.2, 0.9, 2.5, 4.0] {
            let a = script.frame(at: t)
            let b = script.frame(at: t + script.cycle)
            #expect(a.move == b.move && a.armed == b.armed && a.visible == b.visible)
            #expect(abs(a.x - b.x) < 1e-9 && abs(a.y - b.y) < 1e-9 && abs(a.press - b.press) < 1e-9)
        }
    }

    @Test func zoneRects() {
        let right = TrackpadDemoScript.zoneRect(.slide(.right), edgeWidth: 0.08)
        #expect(abs(right.x - 0.92) < 1e-9 && right.y == 0 && abs(right.width - 0.08) < 1e-9 && right.height == 1)
        let corner = TrackpadDemoScript.zoneRect(.press(.topLeft), edgeWidth: 0.08)
        #expect(corner.x == 0 && abs(corner.y - 0.88) < 1e-9 && abs(corner.width - 0.12) < 1e-9 && abs(corner.height - 0.12) < 1e-9)
    }

    @Test func staticFrameIsArmed() {
        let frame = TrackpadDemoScript(options: .defaults).staticFrame
        #expect(frame.armed && frame.visible && frame.press == 1)
        #expect(frame.move == .slide(.right))
        #expect(abs(frame.y - 0.5) < 1e-9)
        #expect(TrackpadDemoScript(options: options(volume: false, brightness: false)).staticFrame.visible == false)
    }
}
