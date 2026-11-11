import Testing
@testable import IslandCore

/// A click on a menu bar activity item that `activateActivity` leaves alone (final review 2026-11-11): the "Open
/// Island" path for the item's tab, and a second click closes what the first opened. Displays: 1 is the MacBook with
/// the rail, 2 the Studio Display with a top island.
@Suite struct MenuBarClickTests {
    func click(pointer: UInt32?, rails: [UInt32] = [1], islands: [UInt32] = [2], railsShowingTab: Set<UInt32> = [],
               panelOpen: Bool = false, panelDisplay: UInt32? = nil, panelShowsTab: Bool = false) -> MenuBarClick {
        MenuBarClick.make(underPointer: pointer, rails: rails, islands: islands, railsShowingTab: railsShowingTab,
                          panelOpen: panelOpen, panelDisplay: panelDisplay, panelShowsTab: panelShowsTab)
    }

    @Test func aClickOnTheStudioDisplaysMenuBarOpensItsIslandNotTheRail() {
        #expect(click(pointer: 2) == .open)
        #expect(PanelRoute.rail(underPointer: 2, rails: [1], islands: [2]) == nil)
    }

    @Test func aClickOnTheRailDisplaysMenuBarOpensThatRail() {
        #expect(click(pointer: 1) == .open)
        #expect(PanelRoute.rail(underPointer: 1, rails: [1], islands: [2]) == 1)
    }

    @Test func aSecondClickClosesTheRailCardItOpened() {
        #expect(click(pointer: 1, railsShowingTab: [1]) == .closeRail(1))
        // Another rail's card for the tab is not this one.
        #expect(click(pointer: 1, rails: [1, 3], railsShowingTab: [3]) == .open)
    }

    @Test func aSecondClickClosesThePanelShowingTheTab() {
        #expect(click(pointer: 2, panelOpen: true, panelDisplay: 2, panelShowsTab: true) == .closePanel)
    }

    @Test func thePanelOpenHereOnAnotherTabSwitchesToTheItemsTab() {
        #expect(click(pointer: 2, panelOpen: true, panelDisplay: 2) == .selectTab)
    }

    @Test func thePanelOpenOnAnotherDisplayClosesThereAndOpensHere() {
        #expect(click(pointer: 3, islands: [2, 3], panelOpen: true, panelDisplay: 2, panelShowsTab: true) == .reopen)
        // The pointer on the rail display with the panel open on the Studio Display: the rail takes it.
        #expect(click(pointer: 1, panelOpen: true, panelDisplay: 2, panelShowsTab: true) == .reopen)
    }

    @Test func aPointerOffEveryIslandLeavesTheOpenPanelWhereItIs() {
        #expect(click(pointer: 9, panelOpen: true, panelDisplay: 2, panelShowsTab: true) == .closePanel)
        #expect(click(pointer: nil, panelOpen: true, panelDisplay: 2) == .selectTab)
    }

    @Test func withNoTopIslandTheFirstRailTakesIt() {
        #expect(click(pointer: nil, rails: [1, 3], islands: []) == .open)
        #expect(click(pointer: nil, rails: [1, 3], islands: [], railsShowingTab: [1]) == .closeRail(1))
    }
}
