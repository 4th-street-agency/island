import SwiftUI
import IslandCore

/// A tool's card beside the rail (Edge Rail step 2, 2026-11-10): the tool's existing panel page in a black card,
/// 300 wide, with the island's expanded corner radius and 14 of padding. The page needs nothing from
/// `IslandRootView` but the dark color scheme and the metrics (which fall back to the model's); both are supplied
/// here, with `narrowPage` so a page lays out for the 272 pt it gets. VoiceOver reads the card as a group named for
/// its tool, and the outline strengthens with Increase Contrast (stress test 2026-11-11).
struct EdgeRailCard: View {
    @ObservedObject var model: AppModel
    let tool: EdgeRailTool
    @Environment(\.colorSchemeContrast) private var contrast

    /// 220, or 380 for the two column pages, which stack into one column at this width: Now Playing (the player over
    /// the utilities) and Breaks (the countdown over the facts, final review 2026-11-10), and for Agents while a
    /// permission prompt waits above the sessions (Isaac 2026-12-22: "build both with the menu bar change").
    static func height(for tool: EdgeRailTool, prompting: Bool) -> CGFloat {
        tool == .media || tool == .breaks || (tool == .agents && prompting) ? 380 : 220
    }

    private static let padding: CGFloat = 14

    var body: some View {
        let radius = model.metrics.corners(for: .expanded).bottom
        Group {
            if let tab = tool.tab {
                PanelPage(model: model, tab: tab)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .padding(Self.padding)
        // Sized by the rail view to the frame `EdgeRailMetrics.card` gives it (shortened on a short screen).
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(EdgeRailInk.outline(contrast), lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
        .environment(\.colorScheme, .dark)
        .environment(\.islandMetrics, model.metrics)
        .environment(\.narrowPage, true)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tool.title)
    }
}
