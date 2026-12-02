import CoreGraphics
import Testing
@testable import IslandCore

/// A press in the menu bar never closes the capture card: on macOS 26 and later the menu bar belongs to another
/// process, so a press on Island's own menu bar item reaches Island as a press outside it (Isaac 2026-11-25: "click
/// doesn't lead anywhere and the menu bar icon disappears").
@Suite("Menu bar strip") struct MenuBarStripTests {
    /// The MacBook (menu bar 37 pt by the camera) with the G95C above it.
    private let macBook = MenuBarStrip.Screen(frame: CGRect(x: 0, y: 0, width: 1736, height: 1133),
                                              visibleFrame: CGRect(x: 0, y: 0, width: 1736, height: 1096))
    private let monitor = MenuBarStrip.Screen(frame: CGRect(x: -1675, y: 1133, width: 5120, height: 1440),
                                              visibleFrame: CGRect(x: -1675, y: 1133, width: 5120, height: 1415))

    @Test func aPressOnTheMenuBarIsInTheStrip() {
        #expect(MenuBarStrip.contains(CGPoint(x: 1500, y: 1120), screens: [macBook, monitor], minimumHeight: 24))
        #expect(MenuBarStrip.contains(CGPoint(x: 1000, y: 2570), screens: [macBook, monitor], minimumHeight: 24))
    }

    @Test func theTopRowCounts() {
        // AppKit reports a pointer pinned at the top of a screen at exactly its maxY.
        #expect(MenuBarStrip.contains(CGPoint(x: 1500, y: 1133), screens: [macBook], minimumHeight: 24))
    }

    @Test func aPressBelowTheMenuBarIsNot() {
        #expect(!MenuBarStrip.contains(CGPoint(x: 1500, y: 1090), screens: [macBook, monitor], minimumHeight: 24))
        #expect(!MenuBarStrip.contains(CGPoint(x: 1000, y: 2540), screens: [macBook, monitor], minimumHeight: 24))
    }

    @Test func theStripBelongsToTheScreenUnderThePoint() {
        // Level with the MacBook's menu bar but out on the monitor's left wing: no screen there.
        #expect(!MenuBarStrip.contains(CGPoint(x: -100, y: 1120), screens: [macBook, monitor], minimumHeight: 24))
    }

    @Test func aHiddenMenuBarStillHasItsHeight() {
        let full = MenuBarStrip.Screen(frame: macBook.frame, visibleFrame: macBook.frame)
        #expect(MenuBarStrip.contains(CGPoint(x: 500, y: 1120), screens: [full], minimumHeight: 24))
        #expect(!MenuBarStrip.contains(CGPoint(x: 500, y: 1100), screens: [full], minimumHeight: 24))
    }
}
