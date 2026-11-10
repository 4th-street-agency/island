import SwiftUI
import IslandCore

/// The rail window's content. The handle is always drawn: black with a 1 pt outline at 16% white and the left
/// corners rounded 2.5 (Edge Rail spec, 2026-11-10). Open, the rail of tool icons slides in from the edge (`hoverIn`
/// opening, `collapse` closing, as the prototype's 64 pt slide and 0.9 scale) and the selected tool is named in a
/// yellow label. Everything is placed in window local, top left origin points.
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel
    @ObservedObject var app: AppModel

    var body: some View {
        let handle = model.metrics.handle
        let open = model.state.isOpen
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 2.5, bottomLeadingRadius: 2.5, bottomTrailingRadius: 0,
                                   topTrailingRadius: 0, style: .continuous)
                .fill(Color.black)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 2.5, bottomLeadingRadius: 2.5, bottomTrailingRadius: 0,
                                           topTrailingRadius: 0, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                .frame(width: handle.width, height: handle.height)
                .offset(x: handle.minX, y: handle.minY)
            rail(open: open)
            card
            label(open: open)
                .animation(IslandMotion.contentIn.animation, value: model.state.selected)
        }
        .frame(width: EdgeRailMetrics.width, height: model.metrics.height, alignment: .topLeading)
    }

    private static let yellow = Color(hex: "#FFD60A") ?? .yellow

    /// 44 wide, black, fully rounded, 1 pt outline at 12% white; one 40 pt row per tool.
    private func rail(open: Bool) -> some View {
        let rail = model.metrics.rail
        let tools = model.state.tools
        return VStack(spacing: 0) {
            ForEach(tools, id: \.self) { tool in
                Button { model.onToolClick?(tool) } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 19))
                        .foregroundStyle(tool == model.state.selected ? Self.yellow : Color.white.opacity(0.86))
                        .frame(width: rail.width, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
            }
        }
        .padding(.vertical, 12)
        .frame(width: rail.width, height: rail.height)
        .background(Capsule(style: .continuous).fill(Color.black))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
        .scaleEffect(open ? 1 : 0.9, anchor: .trailing)
        .offset(x: rail.minX + (open ? 0 : 64), y: rail.minY)
        .opacity(open ? 1 : 0)
        .animation(open ? IslandMotion.hoverIn.animation : IslandMotion.collapse.animation, value: open)
    }

    /// The open card, 12 left of the rail beside its tool. It grows in from the rail with `expand`, swaps its page with
    /// `contentIn` / `contentOut` when another tool is clicked, and leaves with `collapse`.
    @ViewBuilder
    private var card: some View {
        let cardTool = cardTool
        ZStack(alignment: .topLeading) {
            if let tool = cardTool, let index = model.state.tools.firstIndex(of: tool) {
                let frame = model.metrics.card(for: index, height: model.cardHeight)
                EdgeRailCard(model: app, tool: tool)
                    .id(tool)
                    .frame(width: frame.width, height: frame.height)
                    .transition(.asymmetric(insertion: .opacity.animation(IslandMotion.contentIn.animation),
                                            removal: .opacity.animation(IslandMotion.contentOut.animation)))
                    .offset(x: frame.minX, y: frame.minY)
            }
        }
        .frame(width: EdgeRailMetrics.width, height: model.metrics.height, alignment: .topLeading)
        .scaleEffect(cardTool == nil ? 0.9 : 1, anchor: .trailing)
        .opacity(cardTool == nil ? 0 : 1)
        .animation(cardTool == nil ? IslandMotion.collapse.animation : IslandMotion.expand.animation, value: cardTool)
    }

    private var cardTool: EdgeRailTool? {
        if case .card(let tool) = model.state.phase { return tool }
        return nil
    }

    /// The selected tool's name, trailing edge 10 pt left of the rail, centered on the tool; absent with no selection.
    @ViewBuilder
    private func label(open: Bool) -> some View {
        // Hidden while a card is open: it would sit over the card's corner, and the card names its tool.
        if open, cardTool == nil, let tool = model.state.selected, let index = model.state.tools.firstIndex(of: tool) {
            let anchor = model.metrics.labelCenter(for: index)
            Text(tool.title.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(Self.yellow)
                .lineLimit(1)
                .fixedSize()
                .padding(.vertical, 3)
                .padding(.horizontal, 8)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.42)))
                .frame(width: anchor.x, height: 40, alignment: .trailing)
                .offset(x: 0, y: anchor.y - 20)
                .allowsHitTesting(false)
                .transition(.opacity)
        }
    }
}
