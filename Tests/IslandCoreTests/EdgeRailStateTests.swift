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
}
