import SwiftUI
import IslandCore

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
    /// The rings in use (rail rings design, 2026-11-13), in ring order. Empty until the controller feeds them.
    @Published var rings: [EdgeRailRing] = []
    /// A click on a tool icon; set by the controller, which decides between a card and the capture menu.
    var onToolClick: ((EdgeRailTool) -> Void)?
    /// The tab's accessibility action: opens the rail without a pointer (stress test 2026-11-11).
    var onTabActivate: (() -> Void)?
    /// A ring's accessibility action: opens its tool's card without a pointer (rail rings design, 2026-11-13).
    var onRingActivate: ((EdgeRailTool) -> Void)?

    /// The rings for the rest rail's rows, top to bottom: for each ring row of the layout, the ring whose kind's tool it
    /// is. The controller keeps `rings` matched to the layout (the held set), so none is missing in practice; one that
    /// is would be left out and the rows after it drawn a row higher.
    var restRings: [EdgeRailRing] {
        metrics.layout.ringTools.compactMap { tool in rings.first { $0.kind.tool == tool } }
    }

    init(tools: [EdgeRailTool], metrics: EdgeRailMetrics, cardHeight: CGFloat = 0) {
        self.state = EdgeRailState(tools: tools)
        self.metrics = metrics
        self.cardHeight = cardHeight
    }
}
