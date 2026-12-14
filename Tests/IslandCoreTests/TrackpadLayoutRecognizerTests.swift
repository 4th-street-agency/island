import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad layout recognizer") struct TrackpadLayoutRecognizerTests {
    /// Every layout on, Deep (arms at 500).
    private let all = TrackpadOptions(volume: true, brightness: true, tapPlayPause: true, tapMute: true,
                                      sensitivity: 1, edgeWidth: 0.08, firmness: .deep, forceGate: true,
                                      layoutTwo: true, layoutThree: true, layoutFour: true)

    private func only(_ layout: TrackpadWindowLayout) -> TrackpadOptions {
        var o = all
        o.layoutTwo = layout == .two
        o.layoutThree = layout == .three
        o.layoutFour = layout == .four
        return o
    }

    /// `n` contacts (ids 1 to n) 0.1 apart at y 0.5, each at pressure `p`. `dx` moves contact 1 sideways; `size` is
    /// contact 1's size.
    private func press(_ n: Int, _ p: Double, _ t: Double, dx: Double = 0, size: Double = 8) -> TrackpadFrame {
        TrackpadFrame(contacts: (0..<n).map { i in
            TrackpadContact(id: Int32(i + 1), x: 0.3 + 0.1 * Double(i) + (i == 0 ? dx : 0), y: 0.5,
                            size: i == 0 ? size : 8, pressure: p)
        }, time: t)
    }

    /// Only the contacts with these ids, at their `press` positions.
    private func some(_ ids: [Int32], _ p: Double, _ t: Double) -> TrackpadFrame {
        TrackpadFrame(contacts: ids.map {
            TrackpadContact(id: $0, x: 0.3 + 0.1 * Double($0 - 1), y: 0.5, size: 8, pressure: p)
        }, time: t)
    }

    private func lift(_ t: Double) -> TrackpadFrame { TrackpadFrame(contacts: [], time: t) }

    /// One clean press of `n` fingers: land light at `t`, deep at `t + 0.12`, lift at `t + 0.3`. The actions of each
    /// of the three frames.
    private func tap(_ r: inout TrackpadLayoutRecognizer, _ n: Int, at t: Double) -> [[TrackpadAction]] {
        [r.handle(press(n, 80, t), mayArm: true),
         r.handle(press(n, 600, t + 0.12), mayArm: true),
         r.handle(lift(t + 0.3), mayArm: true)]
    }

    @Test func twoFingerDoubleDeepPressLaysOutTwo() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(2, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.12), mayArm: true) == [.arm])
        #expect(r.isArmed)
        #expect(r.handle(lift(1.3), mayArm: true) == [.disarm])
        #expect(!r.isArmed)
        #expect(r.handle(press(2, 80, 1.5), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.62), mayArm: true) == [.arm])
        #expect(r.handle(lift(1.8), mayArm: true) == [.layout(.two), .disarm])
        #expect(r.holdPhase == .idle)
    }

    @Test(arguments: [3, 4]) func threeAndFourFingersLayOutTheirs(n: Int) {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(tap(&r, n, at: 1.0) == [[], [.arm], [.disarm]])
        let layout = TrackpadWindowLayout(fingers: n)!
        #expect(tap(&r, n, at: 1.5) == [[], [.arm], [.layout(layout), .disarm]])
    }

    @Test func singleDeepPressDoesNothing() {
        var r = TrackpadLayoutRecognizer(options: all)
        var out = tap(&r, 2, at: 1.0).flatMap { $0 }
        for now in stride(from: 1.4, through: 2.3, by: 0.1) { out += r.tick(now: now) }
        #expect(out == [.arm, .disarm])
        #expect(r.holdPhase == .idle)
    }

    @Test func secondPressAfterTheGapStartsOver() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = tap(&r, 2, at: 1.0)
        // Lifted at 1.3; the second press lands 0.6 s later.
        #expect(tap(&r, 2, at: 1.9) == [[], [.arm], [.disarm]])
        // That one counts as a first press of its own.
        #expect(tap(&r, 2, at: 2.4) == [[], [.arm], [.layout(.two), .disarm]])
    }

    @Test func lightPressesNeverArm() {
        let frames = [press(2, 80, 1.0), press(2, 450, 1.12), press(2, 450, 1.2), lift(1.3)]
        var deep = TrackpadLayoutRecognizer(options: all)
        #expect(frames.flatMap { deep.handle($0, mayArm: true) } == [])

        var firm = all
        firm.firmness = .firm
        var r = TrackpadLayoutRecognizer(options: firm)
        #expect(frames.flatMap { r.handle($0, mayArm: true) } == [.arm, .disarm])
    }

    @Test func armNeedsEveryFinger() {
        var r = TrackpadLayoutRecognizer(options: all)
        let mixed = TrackpadFrame(contacts: [TrackpadContact(id: 1, x: 0.3, y: 0.5, size: 8, pressure: 600),
                                             TrackpadContact(id: 2, x: 0.4, y: 0.5, size: 8, pressure: 300)],
                                  time: 1.12)
        #expect(r.handle(press(2, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(mixed, mayArm: true) == [])
        #expect(!r.isArmed)
        #expect(r.handle(press(2, 600, 1.2), mayArm: true) == [.arm])
    }

    @Test func armWaitsForTheLandWindow() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(2, 600, 1.0), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.05), mayArm: true) == [])
        #expect(r.holdPhase == .candidate)
        #expect(r.handle(press(2, 600, 1.10), mayArm: true) == [.arm])
    }

    @Test func staggeredLandingCountsEveryFinger() {
        func staggered(_ r: inout TrackpadLayoutRecognizer, at t: Double) -> [TrackpadAction] {
            [press(2, 80, t), press(3, 80, t + 0.06), press(3, 600, t + 0.12), lift(t + 0.3)]
                .flatMap { r.handle($0, mayArm: true) }
        }
        var three = TrackpadLayoutRecognizer(options: only(.three))
        #expect(staggered(&three, at: 1.0) == [.arm, .disarm])
        #expect(staggered(&three, at: 1.5) == [.arm, .layout(.three), .disarm])

        var two = TrackpadLayoutRecognizer(options: only(.two))
        #expect(staggered(&two, at: 1.0) == [])
        #expect(staggered(&two, at: 1.5) == [])
    }

    @Test func fingerAfterTheLandWindowBlocks() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(2, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(press(3, 80, 1.15), mayArm: true) == [])
        #expect(r.handle(press(3, 600, 1.2), mayArm: true) == [])
        #expect(r.holdPhase == .idle)
        // The late finger lifting does not unblock the press.
        #expect(r.handle(press(2, 600, 1.25), mayArm: true) == [])
        #expect(r.handle(lift(1.4), mayArm: true) == [])
        // Every finger lifted: the next press arms.
        #expect(tap(&r, 3, at: 1.5) == [[], [.arm], [.disarm]])
    }

    @Test func fingerAddedWhileArmedSpoilsThePress() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = tap(&r, 2, at: 1.0)
        #expect(r.handle(press(2, 80, 1.5), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.62), mayArm: true) == [.arm])
        #expect(r.handle(press(3, 600, 1.65), mayArm: true) == [])
        #expect(r.isArmed)
        #expect(r.handle(lift(1.8), mayArm: true) == [.disarm])
        // The next valid press is a first press, and the one after it lays out.
        #expect(tap(&r, 2, at: 2.0) == [[], [.arm], [.disarm]])
        #expect(tap(&r, 2, at: 2.5) == [[], [.arm], [.layout(.two), .disarm]])
    }

    @Test func movementBeforeArmingBlocks() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(2, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(press(2, 80, 1.05, dx: 0.04), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.12, dx: 0.04), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.2), mayArm: true) == [])
        #expect(!r.isArmed)
        #expect(r.holdPhase == .idle)
        #expect(r.handle(lift(1.3), mayArm: true) == [])
    }

    @Test func movementWhileArmedSpoilsThePress() {
        func second(dx: Double) -> [TrackpadAction] {
            var r = TrackpadLayoutRecognizer(options: all)
            _ = tap(&r, 2, at: 1.0)
            return [press(2, 80, 1.5), press(2, 600, 1.62), press(2, 300, 1.7, dx: dx), lift(1.8)]
                .flatMap { r.handle($0, mayArm: true) }
        }
        #expect(second(dx: 0.03) == [.arm, .disarm])
        #expect(second(dx: 0.02) == [.arm, .layout(.two), .disarm])

        // A first press that moved does not count either.
        var r = TrackpadLayoutRecognizer(options: all)
        let moved = [press(2, 80, 1.0), press(2, 600, 1.12), press(2, 600, 1.2, dx: 0.03), lift(1.3)]
            .flatMap { r.handle($0, mayArm: true) }
        #expect(moved == [.arm, .disarm])
        #expect(tap(&r, 2, at: 1.5) == [[], [.arm], [.disarm]])
    }

    @Test func longPressDoesNotCount() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = tap(&r, 2, at: 1.0)
        #expect(r.handle(press(2, 80, 1.5), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.62), mayArm: true) == [.arm])
        #expect(r.handle(press(2, 200, 2.5), mayArm: true) == [])
        #expect(r.handle(lift(2.72), mayArm: true) == [.disarm])

        // A long first press is no first press.
        var s = TrackpadLayoutRecognizer(options: all)
        #expect([press(2, 80, 1.0), press(2, 600, 1.12), press(2, 200, 2.0), lift(2.22)]
            .flatMap { s.handle($0, mayArm: true) } == [.arm, .disarm])
        #expect(tap(&s, 2, at: 2.4) == [[], [.arm], [.disarm]])
    }

    @Test func differentCountOnTheSecondPressStartsOver() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(tap(&r, 2, at: 1.0) == [[], [.arm], [.disarm]])
        #expect(tap(&r, 3, at: 1.5) == [[], [.arm], [.disarm]])
        #expect(tap(&r, 3, at: 2.0) == [[], [.arm], [.layout(.three), .disarm]])
    }

    @Test func liftOrderDoesNotMatter() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(3, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(press(3, 600, 1.12), mayArm: true) == [.arm])
        #expect(r.handle(some([1, 3], 600, 1.2), mayArm: true) == [])
        #expect(r.handle(some([1], 400, 1.25), mayArm: true) == [])
        #expect(r.handle(lift(1.3), mayArm: true) == [.disarm])
        #expect(r.handle(press(3, 80, 1.5), mayArm: true) == [])
        #expect(r.handle(press(3, 600, 1.62), mayArm: true) == [.arm])
        #expect(r.handle(some([2, 3], 600, 1.7), mayArm: true) == [])
        #expect(r.handle(some([2], 300, 1.75), mayArm: true) == [])
        #expect(r.isArmed)
        #expect(r.handle(lift(1.8), mayArm: true) == [.layout(.three), .disarm])
    }

    @Test func disabledCountsNeverArm() {
        var r = TrackpadLayoutRecognizer(options: .defaults)
        for n in 2...4 {
            let t = Double(n)
            for frame in [press(n, 80, t), press(n, 600, t + 0.12)] {
                #expect(r.handle(frame, mayArm: true) == [])
                #expect(r.holdPhase == .idle)
            }
            #expect(r.handle(lift(t + 0.3), mayArm: true) == [])
            #expect(r.holdPhase == .idle)
        }
    }

    @Test func palmAndFiveFingersBlock() {
        var palm = TrackpadLayoutRecognizer(options: all)
        #expect([press(2, 80, 1.0, size: 20), press(2, 600, 1.12), lift(1.3)]
            .flatMap { palm.handle($0, mayArm: true) } == [])
        #expect(tap(&palm, 2, at: 1.5) == [[], [.arm], [.disarm]])

        var five = TrackpadLayoutRecognizer(options: all)
        #expect(five.handle(press(5, 80, 1.0), mayArm: true) == [])
        #expect(five.handle(press(5, 600, 1.12), mayArm: true) == [])
        #expect(five.holdPhase == .idle)
        // Down to four is still the same, blocked press.
        #expect(five.handle(press(4, 600, 1.2), mayArm: true) == [])
        #expect(five.handle(lift(1.3), mayArm: true) == [])
    }

    @Test func oneFingerIsLeftAlone() {
        var r = TrackpadLayoutRecognizer(options: all)
        for frame in [press(1, 600, 1.0), press(1, 600, 1.12), press(1, 600, 1.3)] {
            #expect(r.handle(frame, mayArm: true) == [])
            #expect(r.holdPhase == .idle)
        }
        #expect(r.handle(lift(1.4), mayArm: true) == [])
    }

    @Test func mayArmFalseBlocksThePress() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.handle(press(2, 80, 1.0), mayArm: true) == [])
        #expect(r.handle(press(2, 600, 1.05), mayArm: false) == [])
        #expect(r.handle(press(2, 600, 1.12), mayArm: true) == [])
        #expect(r.holdPhase == .idle)
        #expect(r.handle(lift(1.3), mayArm: true) == [])
        #expect(tap(&r, 2, at: 1.5) == [[], [.arm], [.disarm]])
    }

    @Test func holdPhaseFollowsThePress() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = r.handle(press(1, 80, 1.0), mayArm: true)
        #expect(r.holdPhase == .idle)
        _ = r.handle(press(2, 80, 1.02), mayArm: true)
        #expect(r.holdPhase == .candidate)
        _ = r.handle(press(2, 600, 1.12), mayArm: true)
        #expect(r.holdPhase == .armed)
        _ = r.handle(lift(1.3), mayArm: true)
        #expect(r.holdPhase == .idle)
        _ = r.handle(press(2, 80, 1.5, dx: 0.05), mayArm: true)
        #expect(r.holdPhase == .candidate)
        _ = r.handle(press(2, 80, 1.55), mayArm: true)
        #expect(r.holdPhase == .idle)
        _ = r.handle(lift(1.6), mayArm: true)

        var two = TrackpadLayoutRecognizer(options: only(.two))
        _ = two.handle(press(2, 80, 1.0), mayArm: true)
        #expect(two.holdPhase == .candidate)
        _ = two.handle(press(4, 80, 1.02), mayArm: true)
        #expect(two.holdPhase == .idle)
    }

    @Test func watchdogs() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = r.handle(press(2, 80, 1.0), mayArm: true)
        #expect(r.tick(now: 1.29) == [])
        #expect(r.holdPhase == .candidate)
        #expect(r.tick(now: 1.31) == [])
        #expect(r.holdPhase == .idle)

        var a = TrackpadLayoutRecognizer(options: all)
        _ = a.handle(press(2, 80, 1.0), mayArm: true)
        _ = a.handle(press(2, 600, 1.12), mayArm: true)
        #expect(a.tick(now: 2.5) == [])
        #expect(a.isArmed)
        #expect(a.tick(now: 2.72) == [.disarm])
        #expect(!a.isArmed)
        #expect(a.tick(now: 3.0) == [])
    }

    @Test func resetDisarms() {
        var r = TrackpadLayoutRecognizer(options: all)
        #expect(r.reset() == [])
        _ = tap(&r, 2, at: 1.0)
        _ = r.handle(press(2, 80, 1.5), mayArm: true)
        _ = r.handle(press(2, 600, 1.62), mayArm: true)
        #expect(r.reset() == [.disarm])
        #expect(!r.isArmed)
        #expect(r.holdPhase == .idle)
        #expect(r.handle(lift(1.8), mayArm: true) == [])
        // Reset forgets the first press too.
        _ = tap(&r, 2, at: 1.0)
        #expect(r.reset() == [])
        #expect(tap(&r, 2, at: 1.5) == [[], [.arm], [.disarm]])
    }

    @Test func turningTheLayoutOffWhileArmedNeverLaysOut() {
        var r = TrackpadLayoutRecognizer(options: all)
        _ = tap(&r, 2, at: 1.0)
        _ = r.handle(press(2, 80, 1.5), mayArm: true)
        #expect(r.handle(press(2, 600, 1.62), mayArm: true) == [.arm])
        var off = all
        off.layoutTwo = false
        #expect(r.update(options: off) == [])
        #expect(r.isArmed)
        // Back on before the lift: the press stays inert.
        #expect(r.update(options: all) == [])
        #expect(r.handle(lift(1.8), mayArm: true) == [.disarm])
    }
}
