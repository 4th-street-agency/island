import Testing
@testable import IslandCore

/// Which frame of a looping video to show (2026-12-03: a paused Settings preview kept the time it paused at while its
/// start moved later, so the elapsed time went negative and the frame index was -3, crashing `--render-settings`).
@Suite struct FrameLoopTests {
    @Test func framesAdvanceThroughTheLoop() {
        #expect(FrameLoop.index(elapsed: 0, duration: 2, count: 4) == 0)
        #expect(FrameLoop.index(elapsed: 0.5, duration: 2, count: 4) == 1)
        #expect(FrameLoop.index(elapsed: 1.99, duration: 2, count: 4) == 3)
    }

    @Test func theLoopStartsAgainAfterItsDuration() {
        #expect(FrameLoop.index(elapsed: 2, duration: 2, count: 4) == 0)
        #expect(FrameLoop.index(elapsed: 5.5, duration: 2, count: 4) == 3)
    }

    @Test func aNegativeElapsedTimeStaysInTheLoop() {
        #expect(FrameLoop.index(elapsed: -0.5, duration: 2, count: 4) == 3)
        #expect(FrameLoop.index(elapsed: -2, duration: 2, count: 4) == 0)
        #expect(FrameLoop.index(elapsed: -100.25, duration: 2, count: 360) != nil)
    }

    @Test func oneFrameIsAlwaysThatFrame() {
        #expect(FrameLoop.index(elapsed: 7, duration: 2, count: 1) == 0)
        #expect(FrameLoop.index(elapsed: -7, duration: 2, count: 1) == 0)
    }

    @Test func noFramesOrNoLengthHasNoFrame() {
        #expect(FrameLoop.index(elapsed: 1, duration: 2, count: 0) == nil)
        #expect(FrameLoop.index(elapsed: 1, duration: 0, count: 4) == nil)
        #expect(FrameLoop.index(elapsed: .nan, duration: 2, count: 4) == nil)
    }

    @Test func everyAnswerIsAValidIndex() {
        for step in -400...400 {
            let elapsed = Double(step) * 0.037
            if let index = FrameLoop.index(elapsed: elapsed, duration: 6, count: 360) {
                #expect((0..<360).contains(index))
            } else {
                Issue.record("no frame at \(elapsed)")
            }
        }
    }
}
