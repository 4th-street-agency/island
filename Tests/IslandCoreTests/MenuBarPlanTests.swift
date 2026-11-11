import Testing
@testable import IslandCore

/// Menu bar live activities, fix round 1 (Isaac 2026-11-11): the items change by the smallest step, so a click or
/// VoiceOver focus on an item that stays is never lost to a rebuild.
@Suite struct MenuBarPlanTests {
    @Test func theSameIdsInTheSameOrderOnlyUpdate() {
        #expect(MenuBarPlan.make(old: ["agent", "timer"], new: ["agent", "timer"]) == .update)
        #expect(MenuBarPlan.make(old: [], new: []) == .update)
    }

    @Test func aDepartedItemIsRemovedAndTheRestStay() {
        #expect(MenuBarPlan.make(old: ["agent", "timer", "break"], new: ["agent", "break"]) == .remove(["timer"]))
        #expect(MenuBarPlan.make(old: ["agent", "timer", "break"], new: ["timer"]) == .remove(["agent", "break"]))
        #expect(MenuBarPlan.make(old: ["agent", "timer"], new: []) == .remove(["agent", "timer"]))
    }

    @Test func newItemsInFrontArePrependedLeftToRight() {
        #expect(MenuBarPlan.make(old: ["timer", "break"], new: ["agent", "timer", "break"]) == .prepend(["agent"]))
        #expect(MenuBarPlan.make(old: ["break"], new: ["agent", "timer", "break"]) == .prepend(["agent", "timer"]))
        #expect(MenuBarPlan.make(old: [], new: ["agent", "timer"]) == .prepend(["agent", "timer"]))
    }

    @Test func anInsertInTheMiddleAReorderOrARemovalWithAPrependRebuilds() {
        #expect(MenuBarPlan.make(old: ["agent", "break"], new: ["agent", "timer", "break"]) == .rebuild)
        #expect(MenuBarPlan.make(old: ["agent", "timer"], new: ["timer", "agent"]) == .rebuild)
        #expect(MenuBarPlan.make(old: ["agent", "timer"], new: ["peek", "timer"]) == .rebuild)
        #expect(MenuBarPlan.make(old: ["timer"], new: ["timer", "break"]) == .rebuild)
    }
}
