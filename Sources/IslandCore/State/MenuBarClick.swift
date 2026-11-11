import Foundation

/// What a click on a menu bar activity item does when `AppModel.activateActivity` leaves it alone (final review
/// 2026-11-11): the explicit open the "Open Island" menu item takes, for the item's tab. That open is a swipe down on
/// the display under the pointer, and `PanelRoute` hands it to the rail there, else the top island there opens its
/// panel, else the first rail with no top island anywhere. So a click on the Studio Display's menu bar opens that
/// display's panel, not the MacBook rail. A second click on an item whose card or panel tab is already open closes it.
public enum MenuBarClick: Equatable, Sendable {
    /// Swipe down, then select the tab: the "Open Island" path.
    case open
    /// The rail with this display ID shows the tab's card: close it.
    case closeRail(UInt32)
    /// The panel shows the tab where the click would open it: close it.
    case closePanel
    /// The panel is open where the click would open it, on another tab: switch to the item's tab.
    case selectTab
    /// The panel is open on another display: close it, then `open`.
    case reopen

    /// `railsShowingTab`: the rails whose open card is the tab's. `panelDisplay`: the active display, where the open
    /// panel shows.
    public static func make(underPointer: UInt32?, rails: [UInt32], islands: [UInt32], railsShowingTab: Set<UInt32>,
                            panelOpen: Bool, panelDisplay: UInt32?, panelShowsTab: Bool) -> MenuBarClick {
        if let rail = PanelRoute.rail(underPointer: underPointer, rails: rails, islands: islands) {
            if railsShowingTab.contains(rail) { return .closeRail(rail) }
            return panelOpen ? .reopen : .open
        }
        guard panelOpen else { return .open }
        // A swipe down moves the panel only to a top island under the pointer (`ActiveDisplay.opening`).
        if let underPointer, islands.contains(underPointer), underPointer != panelDisplay { return .reopen }
        return panelShowsTab ? .closePanel : .selectTab
    }
}
