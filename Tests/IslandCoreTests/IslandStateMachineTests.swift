import Foundation
import Testing
@testable import IslandCore

@Suite struct IslandStateMachineTests {
    let meeting = LiveActivity(id: "m", kind: .meeting, presentation: .compactWide, startedAt: Date())

    @Test func clickOpensOnTheMatchingTab() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: meeting)
        #expect(machine.isExpanded)
        #expect(machine.selectedTab == .calendar)
        #expect(machine.shapeKind(primary: meeting) == .expanded)
    }

    @Test func clickAgainCloses() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.handle(.click, primary: nil)
        #expect(!machine.isExpanded)
    }

    @Test func openingWithNothingKeepsTheLastTab() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.click, primary: nil)
        #expect(machine.selectedTab == .clipboard)
    }

    @Test func pointerLeavingClosesThePanel() {
        var machine = IslandStateMachine()
        machine.handle(.pointerEntered, primary: nil)
        machine.handle(.click, primary: nil)
        machine.handle(.pointerExited, primary: nil)
        #expect(!machine.isExpanded)
        #expect(!machine.isHovering)
    }

    @Test func hoverOpensOnlyWhenEnabled() {
        var off = IslandStateMachine()
        off.handle(.pointerEntered, primary: nil)
        #expect(!off.isExpanded)
        var on = IslandStateMachine(expandOnHover: true)
        on.handle(.pointerEntered, primary: nil)
        #expect(on.isExpanded)
    }

    @Test func swipesAndEscape() {
        var machine = IslandStateMachine()
        machine.handle(.swipeDown, primary: nil)
        #expect(machine.isExpanded)
        machine.handle(.swipeUp, primary: nil)
        #expect(!machine.isExpanded)
        machine.handle(.swipeDown, primary: nil)
        machine.handle(.escape, primary: nil)
        #expect(!machine.isExpanded)
    }

    @Test func draggingShowsTheDropZoneAndSurvivesPointerExit() {
        var machine = IslandStateMachine()
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.shapeKind(primary: nil) == .dropZone)
        machine.handle(.pointerExited, primary: nil)
        #expect(machine.isDragging)
        machine.handle(.dragEnded, primary: nil)
        #expect(machine.shapeKind(primary: nil) == .idle)
    }

    @Test func draggingWhileExpandedKeepsThePanelOpen() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.isExpanded)
        #expect(machine.shapeKind(primary: nil) == .expanded)
    }

    @Test func draggingWhileExpandedSwitchesToTheTrayTab() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: meeting)
        #expect(machine.selectedTab == .calendar)
        machine.handle(.dragStarted, primary: meeting)
        #expect(machine.selectedTab == .tray)
    }

    @Test func draggingWhileCollapsedKeepsTheSelectedTab() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.selectedTab == .clipboard)
    }

    @Test func collapsedShapeFollowsThePrimaryActivity() {
        let machine = IslandStateMachine()
        #expect(machine.shapeKind(primary: nil) == .idle)
        #expect(machine.shapeKind(primary: meeting) == .compactWide)
    }
}
