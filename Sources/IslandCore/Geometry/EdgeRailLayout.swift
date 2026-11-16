import Foundation

/// The rail's rows, top to bottom (rail rings design, 2026-11-13): the ring tools in use first, drawn as rings in the
/// rest body, then every other visible tool in tool order below the divider. A ring tool whose ring is not in use is
/// one of those other tools, so it heads the rows below the divider, before Timer.
///
/// `ringCapacity` is how many ring tools are visible at all: the rail's tallest form, every enabled ring tool drawn as
/// a ring. `EdgeRailMetrics` places and clamps the rail by that form, so the top stays put while rings come and go
/// (settled reading of the spec: the anchor places the center of the full rest rail). While the rail is open, pressed
/// or being placed, the controller holds the layout it had and applies a new one only at rest (settled reading: the
/// held set of ring rows), so rows never shift under the pointer or a card.
public struct EdgeRailLayout: Equatable, Sendable {
    /// Rows top to bottom: rings first, then the rest in tool order.
    public let tools: [EdgeRailTool]
    /// The leading `tools` drawn as rings.
    public let ringCount: Int
    /// The visible tools that can be rings: the rail's tallest form.
    public let ringCapacity: Int

    /// `visible` in tool order (`EdgeRailTool.visible`); `rings` the tools whose ring is in use. A ring tool that is
    /// not visible is never a ring.
    public init(visible: [EdgeRailTool], rings: Set<EdgeRailTool>) {
        let capable = EdgeRailTool.ringTools.filter { visible.contains($0) }
        let ringed = capable.filter { rings.contains($0) }
        tools = ringed + visible.filter { !ringed.contains($0) }
        ringCount = ringed.count
        ringCapacity = capable.count
    }

    public var ringTools: [EdgeRailTool] { Array(tools.prefix(ringCount)) }
}
