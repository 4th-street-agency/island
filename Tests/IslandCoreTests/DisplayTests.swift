import Foundation
import Testing
@testable import IslandCore

/// The island on all displays (2026-11-02): which displays get an island, which one follows the pointer, and the
/// "Show the island on" picker's rows.
@Suite struct DisplayChoiceTests {
    let studio = DisplayInfo(id: 2, name: "Studio Display", isBuiltIn: false)
    let laptop = DisplayInfo(id: 1, name: "Built-in Retina Display", isBuiltIn: true)

    @Test func mainIsTheMenuBarDisplay() {
        #expect(DisplayChoice.islands(for: "main", screens: [studio, laptop]) == [2])
        #expect(DisplayChoice.islands(for: "", screens: [studio, laptop]) == [2])
    }

    @Test func builtInIsTheLaptopPanelElseTheMainDisplay() {
        #expect(DisplayChoice.islands(for: "builtin", screens: [studio, laptop]) == [1])
        #expect(DisplayChoice.islands(for: "builtin", screens: [studio]) == [2])
    }

    @Test func allIsEveryScreenInScreenOrder() {
        #expect(DisplayChoice.islands(for: "all", screens: [studio, laptop]) == [2, 1])
        #expect(DisplayChoice.islands(for: "all", screens: [laptop]) == [1])
        #expect(DisplayChoice.showsOnAll("all"))
        #expect(!DisplayChoice.showsOnAll("main"))
    }

    @Test func aChosenDisplayIsThatDisplay() {
        #expect(DisplayChoice.islands(for: "1", screens: [studio, laptop]) == [1])
    }

    @Test func aDisconnectedChoiceFallsBackToTheMainDisplay() {
        #expect(DisplayChoice.islands(for: "99", screens: [studio, laptop]) == [2])
        #expect(DisplayChoice.islands(for: "nonsense", screens: [studio, laptop]) == [2])
    }

    @Test func noScreensMeansNoIslands() {
        for choice in ["main", "builtin", "all", "2", ""] {
            #expect(DisplayChoice.islands(for: choice, screens: []).isEmpty, "\(choice)")
        }
    }
}

@Suite struct ActiveDisplayTests {
    @Test func theFirstIslandsMakeTheDisplayUnderThePointerActive() {
        var active = ActiveDisplay()
        var changed = false
        changed = active.islandsChanged([2, 1], underPointer: 1)
        #expect(!changed)
        #expect(active.id == 1)
        var other = ActiveDisplay()
        other.islandsChanged([2, 1], underPointer: nil)
        #expect(other.id == 2)
    }

    @Test func thePointerReachingAnIslandMakesItsDisplayActive() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1], underPointer: 2)
        changed = active.pointerReached(1, islands: [2, 1])
        #expect(changed)
        #expect(active.id == 1)
        // Already active: nothing changes.
        changed = active.pointerReached(1, islands: [2, 1])
        #expect(!changed)
        // A display with no island never becomes active.
        changed = active.pointerReached(7, islands: [2, 1])
        #expect(!changed)
        #expect(active.id == 1)
    }

    @Test func aShortcutOpensOnTheDisplayUnderThePointer() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1], underPointer: 2)
        changed = active.opening(underPointer: 1, islands: [2, 1])
        #expect(changed)
        #expect(active.id == 1)
        // The pointer on a display with no island (or nowhere): the active display stays.
        changed = active.opening(underPointer: 7, islands: [2, 1])
        #expect(!changed)
        changed = active.opening(underPointer: nil, islands: [2, 1])
        #expect(!changed)
        #expect(active.id == 1)
    }

    @Test func losingTheActiveDisplayMovesToTheOneUnderThePointerAndClosesThePanel() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1, 3], underPointer: 1)
        changed = active.islandsChanged([2, 3], underPointer: 3)
        #expect(changed)
        #expect(active.id == 3)
        // Nothing under the pointer has an island: the first island.
        active.pointerReached(2, islands: [2, 3])
        changed = active.islandsChanged([3, 4], underPointer: nil)
        #expect(changed)
        #expect(active.id == 3)
    }

    @Test func anActiveDisplayThatKeepsItsIslandStays() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1], underPointer: 1)
        changed = active.islandsChanged([2, 1, 3], underPointer: 3)
        #expect(!changed)
        #expect(active.id == 1)
    }

    /// One island (every choice but All displays) is always active, and moving it never closes the panel, as before.
    @Test func aSingleIslandIsAlwaysActiveAndNeverClosesThePanel() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2], underPointer: 1)
        #expect(active.id == 2)
        changed = active.islandsChanged([1], underPointer: 2)
        #expect(!changed)
        #expect(active.id == 1)
    }

    /// All displays, the panel open on the Studio Display, the Studio Display unplugged: the one island left is a
    /// different display, so the panel closes rather than jumping to it.
    @Test func losingTheActiveDisplayDownToOneIslandClosesThePanel() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1], underPointer: 2)
        changed = active.islandsChanged([1], underPointer: 1)
        #expect(changed)
        #expect(active.id == 1)
    }

    /// All displays, then one display chosen while the panel is open on the other: the panel closes.
    @Test func choosingOneDisplayOverAllClosesAPanelOpenOnTheOther() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged(DisplayChoice.islands(for: DisplayChoice.all, screens: Self.screens), underPointer: 1)
        #expect(active.id == 1)
        changed = active.islandsChanged(DisplayChoice.islands(for: "2", screens: Self.screens), underPointer: 1)
        #expect(changed)
        #expect(active.id == 2)
        // Choosing the display the panel is on keeps it.
        var other = ActiveDisplay()
        other.islandsChanged(DisplayChoice.islands(for: DisplayChoice.all, screens: Self.screens), underPointer: 2)
        changed = other.islandsChanged(DisplayChoice.islands(for: "2", screens: Self.screens), underPointer: 1)
        #expect(!changed)
        #expect(other.id == 2)
    }

    /// One island that moves (a second display arriving or the choice changing) keeps the panel, even after the
    /// active display kept its island through a change.
    @Test func aLoneIslandMovingKeepsThePanelAfterAnyChange() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([1], underPointer: nil)
        active.islandsChanged([1], underPointer: 2)
        changed = active.islandsChanged([2], underPointer: 2)
        #expect(!changed)
        #expect(active.id == 2)
    }

    private static let screens = [DisplayInfo(id: 2, name: "Studio Display", isBuiltIn: false),
                                  DisplayInfo(id: 1, name: "Built-in Retina Display", isBuiltIn: true)]

    @Test func noIslandsLeavesNoActiveDisplay() {
        var active = ActiveDisplay()
        var changed = false
        active.islandsChanged([2, 1], underPointer: 2)
        changed = active.islandsChanged([], underPointer: nil)
        #expect(changed)
        #expect(active.id == nil)
    }
}

@Suite struct DisplayPickerRowsTests {
    @Test func theFixedChoicesComeFirstThenEachDisplay() {
        let rows = DisplayPickerRows.rows(screens: [
            DisplayInfo(id: 2, name: "Studio Display", isBuiltIn: false),
            DisplayInfo(id: 1, name: "Built-in Retina Display", isBuiltIn: true),
        ], stored: "main", storedName: "")
        #expect(rows.map(\.tag) == ["main", "builtin", "all", "2", "1"])
        #expect(rows.map(\.title) == ["Main display", "Built-in display", "All displays", "Studio Display",
                                      "Built-in Retina Display"])
    }

    @Test func duplicateNamesAreNumbered() {
        let rows = DisplayPickerRows.rows(screens: [
            DisplayInfo(id: 5, name: "LG UltraFine", isBuiltIn: false),
            DisplayInfo(id: 6, name: "LG UltraFine", isBuiltIn: false),
            DisplayInfo(id: 7, name: "LG UltraFine", isBuiltIn: false),
        ], stored: "main", storedName: "")
        #expect(rows.dropFirst(3).map(\.title) == ["LG UltraFine", "LG UltraFine 2", "LG UltraFine 3"])
    }

    @Test func aStoredDisplayThatIsNotConnectedKeepsARow() {
        let screens = [DisplayInfo(id: 1, name: "Built-in Retina Display", isBuiltIn: true)]
        let rows = DisplayPickerRows.rows(screens: screens, stored: "2", storedName: "Studio Display")
        #expect(rows.last == DisplayPickerRow(tag: "2", title: "Studio Display (disconnected)"))
        let unnamed = DisplayPickerRows.rows(screens: screens, stored: "2", storedName: "")
        #expect(unnamed.last?.title == "Display (disconnected)")
        // Connected, or a fixed choice: no extra row.
        #expect(DisplayPickerRows.rows(screens: screens, stored: "1", storedName: "").count == 4)
        #expect(DisplayPickerRows.rows(screens: screens, stored: "all", storedName: "").count == 4)
    }

    @Test func noRowUsesDashes() {
        let rows = DisplayPickerRows.rows(screens: [DisplayInfo(id: 1, name: "A", isBuiltIn: true)],
                                          stored: "9", storedName: "B")
        for row in rows { #expect(!row.title.contains("\u{2014}") && !row.title.contains("\u{2013}")) }
    }
}

/// What an island on a display the pointer is not using draws.
@Suite struct PassiveIslandTests {
    let now = Date(timeIntervalSince1970: 1_000_000)

    @Test func aPassiveIslandIsNeverOpenOrHovered() {
        var machine = IslandStateMachine(expandOnHover: true)
        let meeting = LiveActivity(id: "m", kind: .meeting, presentation: .compactWide, startedAt: now)
        machine.handle(.pointerEntered, primary: meeting)
        #expect(machine.isExpanded && machine.isHovering)
        let passive = machine.passive
        #expect(!passive.isExpanded && !passive.isHovering)
        #expect(passive.shapeKind(primary: meeting) == .compactWide)
        // The child circle stays beside it while the panel is open elsewhere.
        #expect(machine.child(meeting) == nil)
        #expect(passive.child(meeting) == meeting)
    }

    @Test func aPassiveIslandFollowsTheDrag() {
        var machine = IslandStateMachine()
        machine.handle(.dragStarted, primary: nil)
        #expect(machine.passive.shapeKind(primary: nil) == .dropZone)
        machine.handle(.dragEnded, primary: nil)
        #expect(machine.passive.shapeKind(primary: nil) == .idle)
    }

    /// A floating island draws the break countdown as its pill while a notched one keeps it to the side circle, and
    /// asking for the floating island's primary starts no notice's clock.
    @Test func eachStyleDecidesTheSideCircleWithoutStartingANoticeClock() {
        var arbiter = ActivityArbiter()
        let breakNext = LiveActivity(id: "break.next", kind: .screenBreak, presentation: .compact, startedAt: now,
                                     subtitle: "12m", priority: 35, ongoing: true, preferSideCircle: true)
        arbiter.apply(.upsert(breakNext))
        #expect(arbiter.primary(now: now, notchStyle: true) == nil)
        #expect(arbiter.candidate(now: now, notchStyle: false)?.id == "break.next")
        // A notice waiting behind nothing: asking without showing leaves its clock alone, so it is dropped unseen
        // after the wait, while one that was shown lasts its own length from then.
        let peek = LiveActivity(id: "peek", kind: .charging, presentation: .peek, startedAt: now,
                                expiresAt: now.addingTimeInterval(3), title: "Charging")
        arbiter.apply(.upsert(peek))
        #expect(arbiter.candidate(now: now + 30, notchStyle: false)?.id == "peek")
        #expect(arbiter.candidate(now: now + 61, notchStyle: false)?.id == "break.next")
    }
}

/// Where a panel opened without the pointer on an island goes in a mixed setup (final review 2026-11-10): a top island
/// on the Studio Display (2), the rail on the MacBook (1).
@Suite struct PanelRouteTests {
    @Test func theRailUnderThePointerTakesIt() {
        #expect(PanelRoute.rail(underPointer: 1, rails: [1], islands: [2]) == 1)
    }

    @Test func aTopIslandUnderThePointerKeepsIt() {
        #expect(PanelRoute.rail(underPointer: 2, rails: [1], islands: [2]) == nil)
    }

    @Test func withNoTopIslandTheFirstRailTakesIt() {
        #expect(PanelRoute.rail(underPointer: nil, rails: [1, 3], islands: []) == 1)
        #expect(PanelRoute.rail(underPointer: 4, rails: [1, 3], islands: []) == 1)
        #expect(PanelRoute.rail(underPointer: 3, rails: [1, 3], islands: []) == 3)
    }

    @Test func aDisplayWithNeitherLeavesItToTheIsland() {
        #expect(PanelRoute.rail(underPointer: 4, rails: [1], islands: [2]) == nil)
        #expect(PanelRoute.rail(underPointer: nil, rails: [1], islands: [2]) == nil)
    }

    @Test func noRailNoRoute() {
        #expect(PanelRoute.rail(underPointer: 1, rails: [], islands: []) == nil)
        #expect(PanelRoute.rail(underPointer: 1, rails: [], islands: [1]) == nil)
    }
}
