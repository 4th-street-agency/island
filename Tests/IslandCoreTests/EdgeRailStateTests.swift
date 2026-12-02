import Testing
@testable import IslandCore

@Suite struct EdgeRailStateTests {
    private func fresh() -> EdgeRailState { EdgeRailState(tools: EdgeRailTool.allCases) }

    @Test func dwellingOpensTheRailOnTheFirstTool() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        #expect(s.phase == .open)
        #expect(s.selected == EdgeRailTool.allCases.first)
    }

    @Test func aDragNeverOpensIt() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: true))
        #expect(s.phase == .rest)
        #expect(s.selected == nil)
    }

    @Test func noToolsNoRail() {
        var s = fresh()
        s.tools = []
        s.handle(.dwelled(buttonsDown: false))
        #expect(s.phase == .rest)
        #expect(s.selected == nil)
    }

    @Test func hoverSelectsAndClickOpensThatCard() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        s.handle(.hovered(.tray))
        #expect(s.selected == .tray)
        #expect(s.phase == .open)
        s.handle(.clicked(.tray))
        #expect(s.phase == .card(.tray))
        #expect(s.selected == .tray)
    }

    @Test func clickingAnotherToolSwapsTheCard() {
        var s = fresh()
        s.handle(.open(.tray))
        s.handle(.clicked(.timer))
        #expect(s.phase == .card(.timer))
        #expect(s.selected == .timer)
    }

    @Test func leavingOrEscapeClosesEverything() {
        var s = fresh()
        s.handle(.open(.tray))
        s.handle(.left)
        #expect(s.phase == .rest)
        #expect(s.selected == .tray)
        s.handle(.open(.tray))
        s.handle(.escape)
        #expect(s.phase == .rest)
    }

    @Test func openingFromOutsideGoesStraightToTheCard() {
        var s = fresh()
        s.handle(.open(.breaks))
        #expect(s.phase == .card(.breaks))
        #expect(s.selected == .breaks)
    }

    @Test func aToolSwitchedOffWhileItsCardIsOpenClosesIt() {
        var s = fresh()
        s.handle(.open(.calendar))
        s.tools = EdgeRailTool.allCases.filter { $0 != .calendar }
        #expect(s.phase == .rest)
        #expect(s.selected == nil)
    }

    /// An open rail never shows without a selection: switching off the selected tool moves it to the first one left.
    @Test func aToolSwitchedOffWhileSelectedOnTheOpenRailSelectsTheFirstLeft() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        s.handle(.hovered(.calendar))
        s.tools = EdgeRailTool.allCases.filter { $0 != .calendar }
        #expect(s.phase == .open)
        #expect(s.selected == s.tools.first)
    }

    /// Switching off a tool that is not selected keeps the selection where it is.
    @Test func anotherToolSwitchedOffKeepsTheSelection() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        s.handle(.hovered(.calendar))
        s.tools = EdgeRailTool.allCases.filter { $0 != .tray }
        #expect(s.phase == .open)
        #expect(s.selected == .calendar)
    }

    /// Hovering another tool over an open card, then switching that tool off, falls back to the card's own tool.
    @Test func aHoveredToolSwitchedOffOverACardFallsBackToTheCardsTool() {
        var s = fresh()
        s.handle(.open(.tray))
        s.handle(.hovered(.calendar))
        s.tools = EdgeRailTool.allCases.filter { $0 != .calendar }
        #expect(s.phase == .card(.tray))
        #expect(s.selected == .tray)
    }

    /// An open rail that loses every tool goes to rest.
    @Test func anOpenRailThatLosesEveryToolRests() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        s.tools = []
        #expect(s.phase == .rest)
        #expect(s.selected == nil)
    }

    /// At rest a removed selection is still dropped; the next open picks its own tool.
    @Test func aSelectionSwitchedOffAtRestIsDropped() {
        var s = fresh()
        s.handle(.open(.calendar))
        s.handle(.left)
        s.tools = EdgeRailTool.allCases.filter { $0 != .calendar }
        #expect(s.phase == .rest)
        #expect(s.selected == nil)
    }

    // MARK: The tab (controller ruling on Isaac's rail drag, 2026-11-11)

    /// A click on the resting tab opens the rail on the tool nearest the pointer, as the dwell does.
    @Test func aClickOnTheTabOpensOnTheNearestTool() {
        var s = fresh()
        s.handle(.tabClicked(nearest: .agents))
        #expect(s.phase == .open)
        #expect(s.selected == .agents)
        var first = fresh()
        first.handle(.tabClicked(nearest: nil))
        #expect(first.phase == .open)
        #expect(first.selected == EdgeRailTool.allCases.first)
    }

    /// A plain click on the tab while the rail (or a card) is already open leaves it as it is.
    @Test func aClickOnTheTabLeavesAnOpenRailOpen() {
        var s = fresh()
        s.handle(.dwelled(buttonsDown: false))
        s.handle(.hovered(.timer))
        s.handle(.tabClicked(nearest: .tray))
        #expect(s.phase == .open)
        #expect(s.selected == .timer)
        s.handle(.clicked(.media))
        s.handle(.tabClicked(nearest: .tray))
        #expect(s.phase == .card(.media))
        #expect(s.selected == .media)
    }

    @Test func aClickOnTheTabOfAnEmptyRailDoesNothing() {
        var s = fresh()
        s.tools = []
        s.handle(.tabClicked(nearest: nil))
        #expect(s.phase == .rest)
    }

    /// The tab lifting folds the rail and any card away at once; the selection stays for the next open.
    @Test func liftingTheTabClosesTheRailAndItsCard() {
        var open = fresh()
        open.handle(.dwelled(buttonsDown: false))
        open.handle(.hovered(.calendar))
        open.handle(.tabLifted)
        #expect(open.phase == .rest)
        #expect(open.selected == .calendar)
        var card = fresh()
        card.handle(.open(.tray))
        card.handle(.tabLifted)
        #expect(card.phase == .rest)
        var rest = fresh()
        rest.handle(.tabLifted)
        #expect(rest.phase == .rest)
    }
}
