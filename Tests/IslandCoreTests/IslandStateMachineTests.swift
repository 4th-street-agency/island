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

    // A running timer: a click, a hover or a swipe down on it asks for the Timer page.
    let timer = LiveActivity(id: "timer", kind: .timer, presentation: .compact, startedAt: Date())

    @Test func clickingARunningTimerOpensTheTimerPage() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.click, primary: timer)
        #expect(machine.isExpanded)
        #expect(machine.selectedTab == .timer)
    }

    // The pre-break countdown: a click opens the Breaks page, which has no tab icon either.
    let breakCountdown = LiveActivity(id: "break.countdown", kind: .screenBreak, presentation: .compact, startedAt: Date())

    @Test func clickingTheBreakCountdownOpensTheBreaksPage() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.click, primary: breakCountdown)
        #expect(machine.isExpanded)
        #expect(machine.selectedTab == .breaks)
    }

    /// Isaac 2026-10-02: a swipe down opens the live activity's page too, like a click or a hover.
    @Test func swipingDownOpensTheLiveActivitysTab() {
        for (activity, tab) in [(timer, PanelTab.timer), (breakCountdown, .breaks), (meeting, .calendar)] {
            var machine = IslandStateMachine()
            machine.handle(.selectTab(.clipboard), primary: nil)
            machine.handle(.swipeDown, primary: activity)
            #expect(machine.isExpanded)
            #expect(machine.selectedTab == tab)
        }
    }

    @Test func swipingDownWithNothingLiveKeepsTheLastTab() {
        var machine = IslandStateMachine()
        machine.handle(.selectTab(.clipboard), primary: nil)
        machine.handle(.swipeDown, primary: nil)
        #expect(machine.selectedTab == .clipboard)
    }

    /// Isaac 2026-10-02: hovering over a live activity opens its tab, as a click does (it used to keep the last tab
    /// for a timer or a break).
    @Test func hoverOpensTheLiveActivitysTab() {
        for (activity, tab) in [(timer, PanelTab.timer), (breakCountdown, .breaks), (meeting, .calendar)] {
            var machine = IslandStateMachine(expandOnHover: true)
            machine.handle(.selectTab(.tray), primary: nil)
            machine.handle(.pointerEntered, primary: activity)
            #expect(machine.isExpanded)
            #expect(machine.selectedTab == tab)
        }
    }

    @Test func hoverWithNothingLiveOrNoTabKeepsTheLastTab() {
        let hud = LiveActivity(id: "hud", kind: .hud, presentation: .compact, startedAt: Date())
        for primary in [nil, hud] {
            var machine = IslandStateMachine(expandOnHover: true)
            machine.handle(.selectTab(.tray), primary: nil)
            machine.handle(.pointerEntered, primary: primary)
            #expect(machine.isExpanded)
            #expect(machine.selectedTab == .tray)
        }
    }

    @Test func otherActivitiesStillOpenTheirTabOnEveryEntrance() {
        var swipe = IslandStateMachine()
        swipe.handle(.swipeDown, primary: meeting)
        #expect(swipe.selectedTab == .calendar)
    }
}

/// Capture card (2026-10-05): its buttons take its clicks, and hovering it never swaps it for the panel.
@Suite struct CaptureCardStateTests {
    let captureCard = LiveActivity(id: "capture.card", kind: .screenshot, presentation: .card, startedAt: Date())

    @Test func aCardPresentationIsTheCaptureCardShape() {
        #expect(captureCard.shapeKind == .captureCard)
        #expect(!captureCard.isOngoing)
    }

    @Test func hoveringACaptureCardNeverOpensThePanel() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.pointerEntered, primary: captureCard)
        #expect(!machine.isExpanded)
        #expect(machine.shapeKind(primary: captureCard) == .captureCard)
    }

    @Test func clickingACaptureCardDoesNothing() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: captureCard)
        #expect(!machine.isExpanded)
    }
}

/// Isaac 2026-10-06: dragging a file onto the island opened the panel (expand on hover) instead of the drop zone,
/// so the file could not be dropped into the tray.
@Suite struct DragHoverTests {
    let media = LiveActivity(id: "media", kind: .nowPlaying, presentation: .compact, startedAt: Date())

    @Test func hoveringDuringADragKeepsTheDropZone() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.dragStarted, primary: media)
        machine.handle(.pointerEntered, primary: media)
        #expect(!machine.isExpanded)
        #expect(machine.shapeKind(primary: media) == .dropZone)
    }

    @Test func hoverStillOpensThePanelWhenNothingIsDragged() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.pointerEntered, primary: media)
        #expect(machine.isExpanded)
    }

    @Test func aDragThatEndsWithThePointerStillOverTheIslandDoesNotOpenIt() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.dragStarted, primary: media)
        machine.handle(.pointerEntered, primary: media)
        machine.handle(.dragEnded, primary: media)
        #expect(!machine.isExpanded)
        #expect(machine.shapeKind(primary: media) == .compact)
    }
}

/// Tray multi-select (2026-10-06): while the tray has a selection the panel stays open when the pointer leaves.
@Suite struct HoldsOpenTests {
    @Test func aHeldPanelStaysOpenWhenThePointerLeaves() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.holdsOpen = true
        machine.handle(.pointerExited, primary: nil)
        #expect(machine.isExpanded)
        // Escape still closes it.
        machine.handle(.escape, primary: nil)
        #expect(!machine.isExpanded)
    }

    @Test func notHeldItClosesAsBefore() {
        var machine = IslandStateMachine()
        machine.handle(.click, primary: nil)
        machine.handle(.pointerExited, primary: nil)
        #expect(!machine.isExpanded)
    }
}

/// Stress test (2026-10-30): with hover opening on, hovering a pill whose click does its own thing ("Needs you",
/// "Capture in 3", "Record in 3", "Allow Screen Recording") opened the panel first, so that click never fired.
@Suite struct ClickActionableHoverTests {
    let waiting = LiveActivity(id: "agent.1", kind: .agentWaiting, presentation: .compact, startedAt: Date(),
                               clickActionable: true)

    @Test func activitiesAreNotClickActionableByDefault() {
        #expect(!LiveActivity(id: "m", kind: .nowPlaying, presentation: .compact, startedAt: Date()).clickActionable)
        #expect(waiting.clickActionable)
    }

    @Test func hoverNeverOpensOverAClickActionableActivity() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.pointerEntered, primary: waiting)
        #expect(!machine.isExpanded)
        #expect(machine.isHovering)
        #expect(machine.shapeKind(primary: waiting) == .compact)
    }

    @Test func aClickTheAppDoesNotTakeStillOpensIt() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.click, primary: waiting)
        #expect(machine.isExpanded)
        #expect(machine.selectedTab == .agents)
    }

    @Test func aSwipeDownStillOpensIt() {
        var machine = IslandStateMachine(expandOnHover: true)
        machine.handle(.swipeDown, primary: waiting)
        #expect(machine.isExpanded)
    }
}
