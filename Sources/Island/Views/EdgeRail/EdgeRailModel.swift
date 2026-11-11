import SwiftUI
import IslandCore

/// The chips above and below the tab (Edge Rail step 3, 2026-11-11), before `EdgeRailMetrics.chipFrames` cuts them.
struct EdgeChipLists: Equatable {
    var above: [EdgeChip] = []
    var below: [EdgeChip] = []
}

/// What the chip layer draws, kept apart from `EdgeRailModel` so a timer chip ticking every second redraws only the
/// chips and not the whole rail view (Task 3 review, 2026-11-11). Set by the controller.
@MainActor
final class EdgeChipStore: ObservableObject {
    /// The live activities and notices drawn on the edge; set by the controller for its display.
    @Published var lists = EdgeChipLists()
    /// The chip the pointer rests on (its `id`), whose text the label shows; nil when none.
    @Published var hoveredID: String?
}

/// What the rail window draws (Edge Rail step 2, 2026-11-10): the interaction state, the frames for the current tool
/// count and screen height, and the height the open card measured. The controller owns it and updates it on a change.
@MainActor
final class EdgeRailModel: ObservableObject {
    @Published var state: EdgeRailState
    @Published var metrics: EdgeRailMetrics
    @Published var cardHeight: CGFloat
    /// The user hid Island from the menu bar item: the handle fades out with the island (final review 2026-11-10).
    @Published var hidden = false
    /// The tab is being dragged or is snapping to its new place: a floating copy draws it, so the rail window leaves
    /// its own out until it is placed (rail drag, Isaac 2026-11-11).
    @Published var tabHidden = false
    /// The chips, observed by the chip layer alone.
    let chipStore = EdgeChipStore()
    /// A click on a chip (or its accessibility action); set by the controller, which decides what it opens.
    var onChipClick: ((EdgeChip) -> Void)?
    /// A click on a tool icon; set by the controller, which decides between a card and the capture menu.
    var onToolClick: ((EdgeRailTool) -> Void)?
    /// The tab's accessibility action: opens the rail without a pointer (stress test 2026-11-11).
    var onTabActivate: (() -> Void)?

    init(tools: [EdgeRailTool], metrics: EdgeRailMetrics, cardHeight: CGFloat = 0) {
        self.state = EdgeRailState(tools: tools)
        self.metrics = metrics
        self.cardHeight = cardHeight
    }
}
