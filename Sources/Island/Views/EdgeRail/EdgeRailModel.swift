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
    /// The rings drawn (rail rings design, 2026-11-13), in ring order: the rings in use at rest, the held set while the
    /// rail is open, pressed or being placed. Fed once a second by the controller.
    @Published var rings: [EdgeRailRing] = []
    /// A click on a tool icon; set by the controller, which decides between a card and the capture menu.
    var onToolClick: ((EdgeRailTool) -> Void)?
    /// The tab's accessibility action: opens the rail without a pointer (stress test 2026-11-11).
    var onTabActivate: (() -> Void)?
    /// A ring's accessibility action: opens its tool's card without a pointer (rail rings design, 2026-11-13).
    var onRingActivate: ((EdgeRailTool) -> Void)?

    /// The rings for the rest rail's rows, top to bottom, one per ring row of the layout and in its order, so ring i is
    /// always drawn at `rowFrame(i)` (controller ruling on Task 4, 2026-11-16: never a list that shifts rows up when
    /// one is missing). The controller builds the layout and `rings` from one held set, so every ring row has its ring;
    /// a debug build stops if one does not, and a release build draws that row as an empty ring rather than move the
    /// rows below it.
    var restRings: [EdgeRailRing] {
        metrics.layout.ringTools.map { tool in
            if let ring = rings.first(where: { $0.kind.tool == tool }) { return ring }
            assertionFailure("ring row \(tool.rawValue) has no ring: the layout and the rings must be one held set")
            let kind = EdgeRailRing.Kind.allCases.first { $0.tool == tool } ?? .music
            return EdgeRailRing(kind: kind, progress: 0, value: "", spoken: tool.title)
        }
    }

    init(tools: [EdgeRailTool], metrics: EdgeRailMetrics, cardHeight: CGFloat = 0) {
        self.state = EdgeRailState(tools: tools)
        self.metrics = metrics
        self.cardHeight = cardHeight
    }
}
