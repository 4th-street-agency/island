import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad frame merger") struct TrackpadFrameMergerTests {
    private func c(_ id: Int32, _ x: Double = 0.5, _ y: Double = 0.5) -> TrackpadContact {
        TrackpadContact(id: id, x: x, y: y, size: 8)
    }

    @Test func touchingStatesAreKept() {
        #expect(TrackpadTouch.contact(identifier: 2, state: 3, x: 0.4, y: 0.6, majorAxis: 9)
            == TrackpadContact(id: 2, x: Double(Float(0.4)), y: Double(Float(0.6)), size: 9))
        #expect(TrackpadTouch.contact(identifier: 2, state: 4, x: 0.4, y: 0.6, majorAxis: 9) != nil)
        for state: Int32 in [0, 1, 2, 5, 6, 7] {
            #expect(TrackpadTouch.contact(identifier: 2, state: state, x: 0.4, y: 0.6, majorAxis: 9) == nil)
        }
    }

    @Test func positionsOutsideThePadAreDropped() {
        #expect(TrackpadTouch.contact(identifier: 1, state: 4, x: 0, y: 1, majorAxis: 9) != nil)
        #expect(TrackpadTouch.contact(identifier: 1, state: 4, x: -0.01, y: 0.5, majorAxis: 9) == nil)
        #expect(TrackpadTouch.contact(identifier: 1, state: 4, x: 0.5, y: 1.01, majorAxis: 9) == nil)
        #expect(TrackpadTouch.contact(identifier: 1, state: 4, x: .nan, y: 0.5, majorAxis: 9) == nil)
        #expect(TrackpadTouch.contact(identifier: 1, state: 4, x: 0.5, y: .infinity, majorAxis: 9) == nil)
    }

    @Test func aNonFiniteSizeCountsAsAPalm() {
        let contact = TrackpadTouch.contact(identifier: 1, state: 4, x: 0.5, y: 0.5, majorAxis: .nan)
        #expect(contact.map { $0.size > TrackpadGestureRecognizer.palmSize } == true)
    }

    @Test func oneDevicePassesThrough() {
        var m = TrackpadFrameMerger()
        #expect(m.merge(device: 7, contacts: [c(1), c(2)], time: 1) == TrackpadFrame(contacts: [c(1), c(2)], time: 1))
        #expect(m.merge(device: 7, contacts: [], time: 1.01) == TrackpadFrame(contacts: [], time: 1.01))
    }

    @Test func anEmptyFrameFromAnotherPadIsNotALift() {
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1, 0.96, 0.4)], time: 1)
        let frame = m.merge(device: 2, contacts: [], time: 1.01)
        #expect(frame.contacts.count == 1)
        #expect(frame.contacts.first?.y == 0.4)
    }

    @Test func contactsOnTwoPadsAddUpWithDistinctIDs() {
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1)], time: 1)
        let frame = m.merge(device: 2, contacts: [c(1)], time: 1.01)
        #expect(frame.contacts.count == 2)
        #expect(Set(frame.contacts.map(\.id)).count == 2)
    }

    @Test func aSilentPadIsForgotten() {
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1)], time: 1)
        #expect(m.merge(device: 2, contacts: [c(1)], time: 2.49).contacts.count == 2)
        #expect(m.merge(device: 2, contacts: [c(1)], time: 2.51).contacts.count == 1)
        #expect(m.merge(device: 2, contacts: [], time: 2.52).contacts.isEmpty)
    }

    @Test func aStationaryFingerOutlastsAnotherPadUntilTheSlideWatchdog() {
        // A finger held still on pad 1 may send no frames; an empty frame from pad 2 must not lift it before the
        // recognizer's slide watchdog would.
        #expect(TrackpadFrameMerger.staleAfter >= TrackpadGestureRecognizer.slideWatchdog)
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1, 0.96, 0.5)], time: 1)
        #expect(m.merge(device: 2, contacts: [], time: 1.4).contacts.count == 1)
        #expect(m.merge(device: 2, contacts: [], time: 2.4).contacts.count == 1)
    }

    @Test func oneSilentPadKeepsItsFinger() {
        // A single pad is never stale against itself: its own next frame replaces its contacts.
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1, 0.96, 0.5)], time: 1)
        #expect(m.merge(device: 1, contacts: [c(1, 0.96, 0.6)], time: 9).contacts.first?.y == 0.6)
    }

    @Test func resetForgetsEveryPad() {
        var m = TrackpadFrameMerger()
        _ = m.merge(device: 1, contacts: [c(1)], time: 1)
        m.reset()
        #expect(m.merge(device: 2, contacts: [], time: 1.01).contacts.isEmpty)
    }

    @Test func frameTimeKeepsTheReportedClockWhenItAgrees() {
        #expect(TrackpadFrameMerger.frameTime(reported: 100.5, receivedAt: 100.6) == 100.5)
        #expect(TrackpadFrameMerger.frameTime(reported: 5, receivedAt: 100) == 100)
        #expect(TrackpadFrameMerger.frameTime(reported: 200, receivedAt: 100) == 100)
        #expect(TrackpadFrameMerger.frameTime(reported: .nan, receivedAt: 100) == 100)
    }
}
