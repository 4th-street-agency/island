import CoreGraphics
import Foundation
import Testing
@testable import IslandCore

@Suite("Window layouts") struct WindowLayoutTests {
    private let visible = CGRect(x: 0, y: 70, width: 1512, height: 874)
    private let primaryHeight: CGFloat = 982

    private func frames(_ layout: TrackpadWindowLayout, count: Int, visible: CGRect? = nil) -> [CGRect] {
        WindowLayoutGeometry.axFrames(layout, windowCount: count, visibleFrame: visible ?? self.visible,
                                      primaryHeight: primaryHeight)
    }

    @Test func twoWindowsSplitTheVisibleFrame() {
        #expect(frames(.two, count: 2) == [CGRect(x: 0, y: 38, width: 756, height: 874),
                                           CGRect(x: 756, y: 38, width: 756, height: 874)])
    }

    @Test func threeWindowsHalfAndRightQuarters() {
        #expect(frames(.three, count: 3) == [CGRect(x: 0, y: 38, width: 756, height: 874),
                                             CGRect(x: 756, y: 38, width: 756, height: 437),
                                             CGRect(x: 756, y: 475, width: 756, height: 437)])
    }

    @Test func fourWindowsQuadrants() {
        #expect(frames(.four, count: 4) == [CGRect(x: 0, y: 38, width: 756, height: 437),
                                            CGRect(x: 756, y: 38, width: 756, height: 437),
                                            CGRect(x: 0, y: 475, width: 756, height: 437),
                                            CGRect(x: 756, y: 475, width: 756, height: 437)])
    }

    @Test func oddSizesRoundDownToTheLeftAndBottom() {
        let odd = CGRect(x: 0, y: 0, width: 1511, height: 873)
        let two = WindowLayoutGeometry.slots(.two, in: odd)
        #expect(two[0].width == 755)
        #expect(two[1].minX == 755)
        #expect(two[1].width == 756)
        let four = WindowLayoutGeometry.slots(.four, in: odd)
        #expect(four[2].height == 436)
        #expect(four[0].height == 437)
        for layout in [TrackpadWindowLayout.two, .four] {
            let slots = WindowLayoutGeometry.slots(layout, in: odd)
            let area = slots.reduce(CGFloat(0)) { $0 + $1.width * $1.height }
            #expect(area == odd.width * odd.height)
            for i in slots.indices {
                for j in slots.indices where j > i {
                    let overlap = slots[i].intersection(slots[j])
                    #expect(overlap.isNull || overlap.width * overlap.height == 0)
                }
            }
            #expect(slots.reduce(CGRect.null) { $0.union($1) } == odd)
        }
    }

    @Test func slotsOnAScreenAboveTheMainOne() {
        let above = CGRect(x: 0, y: 982, width: 2560, height: 1415)
        #expect(frames(.two, count: 2, visible: above)[0] == CGRect(x: 0, y: -1415, width: 1280, height: 1415))
    }

    @Test func slotsOnAScreenLeftOfTheMainOne() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        #expect(frames(.two, count: 2, visible: left)[0] == CGRect(x: -1920, y: -73, width: 960, height: 1055))
    }

    @Test func oneWindowMovesNothing() {
        #expect(frames(.four, count: 0).isEmpty)
        #expect(frames(.four, count: 1).isEmpty)
    }

    @Test func fewerWindowsFillTheFirstSlots() {
        #expect(frames(.four, count: 3) == [CGRect(x: 0, y: 38, width: 756, height: 437),
                                            CGRect(x: 756, y: 38, width: 756, height: 437),
                                            CGRect(x: 0, y: 475, width: 756, height: 437)])
    }

    @Test func screenUnderThePointer() {
        let main = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let above = CGRect(x: 0, y: 982, width: 2560, height: 1415)
        #expect(WindowLayoutGeometry.screenIndex(containing: CGPoint(x: 100, y: 982), frames: [main, above]) == 1)
        #expect(WindowLayoutGeometry.screenIndex(containing: CGPoint(x: 1512, y: 500), frames: [main]) == 0)
        #expect(WindowLayoutGeometry.screenIndex(containing: CGPoint(x: 5000, y: 5000), frames: [main, above]) == nil)
    }

    @Test func parsesAWindowDictionary() {
        let info: [String: Any] = [
            kCGWindowNumber as String: 42, kCGWindowOwnerPID as String: 7,
            kCGWindowBounds as String: ["X": 10, "Y": 20, "Width": 300.5, "Height": 200],
            kCGWindowLayer as String: 0, kCGWindowAlpha as String: 1.0, kCGWindowName as String: "Doc",
        ]
        #expect(LayoutWindow(info: info) == LayoutWindow(id: 42, pid: 7, frame: CGRect(x: 10, y: 20, width: 300.5, height: 200),
                                                         layer: 0, alpha: 1, title: "Doc"))
        var empty = info
        empty[kCGWindowName as String] = ""
        #expect(LayoutWindow(info: empty)?.title == nil)
        empty[kCGWindowName as String] = nil
        #expect(LayoutWindow(info: empty)?.title == nil)
    }

    @Test func rejectsAWindowWithoutBounds() {
        #expect(LayoutWindow(info: [kCGWindowNumber as String: 1, kCGWindowOwnerPID as String: 2]) == nil)
    }

    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let other = CGRect(x: 1000, y: 0, width: 1000, height: 800)

    private func win(_ id: UInt32, pid: Int32 = 1, frame: CGRect = CGRect(x: 100, y: 100, width: 400, height: 300),
                     layer: Int = 0, alpha: Double = 1, title: String? = nil) -> LayoutWindow {
        LayoutWindow(id: id, pid: pid, frame: frame, layer: layer, alpha: alpha, title: title)
    }

    @Test func candidatesKeepOrderAndFilter() {
        let windows = [
            win(1), win(2, layer: 8), win(3, alpha: 0), win(4, frame: CGRect(x: 100, y: 100, width: 60, height: 300)),
            win(5, pid: 99), win(6, frame: CGRect(x: 900, y: 100, width: 400, height: 300)), win(7, pid: 3),
        ]
        let kept = WindowLayoutPicker.candidates(windows, ownPID: 99, screen: screen, screens: [screen, other])
        #expect(kept.map(\.id) == [1, 7])
    }

    @Test func assignMatchesByFrame() {
        let a = win(1), b = win(2, frame: CGRect(x: 500, y: 50, width: 300, height: 300))
        let ax = [Int32(1): [AXWindowSnapshot(frame: b.frame.offsetBy(dx: 1, dy: -1)), AXWindowSnapshot(frame: a.frame)]]
        let result = WindowLayoutPicker.assign([a, b], ax: ax, limit: 4)
        #expect(result.map(\.window.id) == [1, 2])
        #expect(result.map(\.axIndex) == [1, 0])
    }

    @Test func titleBreaksATie() {
        let a = win(1, title: "Two")
        let ax = [Int32(1): [AXWindowSnapshot(frame: a.frame, title: "One"), AXWindowSnapshot(frame: a.frame, title: "Two")]]
        #expect(WindowLayoutPicker.assign([a], ax: ax, limit: 4).map(\.axIndex) == [1])
    }

    @Test func aMismatchedTitleFallsBackToAXOrder() {
        let a = win(1, title: "Nope")
        let ax = [Int32(1): [AXWindowSnapshot(frame: a.frame, title: "One"), AXWindowSnapshot(frame: a.frame, title: "Two")]]
        #expect(WindowLayoutPicker.assign([a], ax: ax, limit: 4).map(\.axIndex) == [0])
    }

    @Test func unmatchedWindowIsSkipped() {
        let a = win(1, pid: 1), b = win(2, pid: 2)
        let c = win(3, pid: 3)
        let ax = [Int32(2): [AXWindowSnapshot(frame: b.frame)], Int32(3): [AXWindowSnapshot(frame: c.frame)]]
        #expect(WindowLayoutPicker.assign([a, b, c], ax: ax, limit: 2).map(\.window.id) == [2, 3])
    }

    @Test func nonStandardMinimizedFullScreenAndFixedWindowsNeverMatch() {
        let a = win(1)
        for snapshot in [AXWindowSnapshot(frame: a.frame, standard: false), AXWindowSnapshot(frame: a.frame, minimized: true),
                         AXWindowSnapshot(frame: a.frame, fullScreen: true), AXWindowSnapshot(frame: a.frame, settable: false),
                         AXWindowSnapshot(frame: a.frame.offsetBy(dx: 3, dy: 0))] {
            #expect(WindowLayoutPicker.assign([a], ax: [1: [snapshot]], limit: 4).isEmpty)
        }
    }

    @Test func anAXWindowIsUsedOnce() {
        let a = win(1), b = win(2)
        let ax = [Int32(1): [AXWindowSnapshot(frame: a.frame)]]
        #expect(WindowLayoutPicker.assign([a, b], ax: ax, limit: 4).map(\.window.id) == [1])
    }

    @Test func assignStopsAtTheLimit() {
        let windows = (1...4).map { win(UInt32($0), pid: Int32($0)) }
        let ax = Dictionary(uniqueKeysWithValues: windows.map { (Int32($0.id), [AXWindowSnapshot(frame: $0.frame)]) })
        #expect(WindowLayoutPicker.assign(windows, ax: ax, limit: 2).count == 2)
    }
}
