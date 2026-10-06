import Foundation
import Testing
@testable import IslandCore

@Suite struct TraySelectionTests {
    let order = (0..<6).map { _ in UUID() }

    @Test func aClickSelectsJustThatCard() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.click([order[3]])
        #expect(selection.selected == [order[3]])
        #expect(selection.count == 1)
    }

    @Test func commandClickAddsAndRemoves() {
        var selection = TraySelection()
        selection.click([order[0]])
        selection.toggle([order[2]])
        #expect(selection.selected == [order[0], order[2]])
        selection.toggle([order[0]])
        #expect(selection.selected == [order[2]])
    }

    @Test func aStackStandsForItsScreenshots() {
        var selection = TraySelection()
        let stack = Array(order[1...3])
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .full)
        #expect(selection.count == 3)
        selection.toggle([order[2]])
        #expect(selection.state(of: stack) == .partial)
        // Command-clicking a partly selected stack selects all of it.
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .full)
        selection.toggle(stack)
        #expect(selection.state(of: stack) == .none)
    }

    @Test func shiftClickSelectsTheRunFromTheLastClick() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.extend(to: [order[4]], order: order)
        #expect(selection.ordered(order) == Array(order[1...4]))
        // Backwards from the same anchor.
        selection.extend(to: [order[0]], order: order)
        #expect(selection.ordered(order) == Array(order[0...1]))
    }

    @Test func shiftClickFromAStackKeepsTheWholeStack() {
        var selection = TraySelection()
        let stack = Array(order[1...3])
        selection.toggle(stack)
        selection.extend(to: [order[0]], order: order)
        #expect(selection.ordered(order) == Array(order[0...3]))
        #expect(selection.state(of: stack) == .full)
    }

    @Test func shiftClickWithNoAnchorIsAPlainClick() {
        var selection = TraySelection()
        selection.extend(to: [order[3]], order: order)
        #expect(selection.selected == [order[3]])
    }

    @Test func selectAllAndClear() {
        var selection = TraySelection()
        selection.selectAll(order)
        #expect(selection.count == 6)
        selection.clear()
        #expect(selection.isEmpty)
    }

    @Test func itemsThatLeaveTheTrayLeaveTheSelection() {
        var selection = TraySelection()
        selection.selectAll(order)
        selection.keep(only: Set(order[2...]))
        #expect(selection.ordered(order) == Array(order[2...]))
        // The anchor left too: Shift now acts as a plain click.
        selection.click([order[0]])
        selection.keep(only: Set(order[1...]))
        selection.extend(to: [order[4]], order: order)
        #expect(selection.selected == [order[4]])
    }

    @Test func aSelectedCardDragsTheWholeSelection() {
        var selection = TraySelection()
        selection.click([order[1]])
        selection.toggle([order[4]])
        #expect(selection.dragSet(for: [order[4]], order: order) == [order[1], order[4]])
        // An unselected card drags itself only.
        #expect(selection.dragSet(for: [order[5]], order: order) == [order[5]])
    }

    @Test func aPartlySelectedCardDragsItsOwnItems() {
        var selection = TraySelection()
        selection.click([order[2]])
        let stack = Array(order[1...3])
        #expect(selection.dragSet(for: stack, order: order) == stack)
    }
}
