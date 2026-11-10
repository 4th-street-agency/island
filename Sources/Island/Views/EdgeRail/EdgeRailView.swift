import SwiftUI
import IslandCore

/// The rail window's content. The handle is always drawn: black with a 1 pt outline at 16% white and the left
/// corners rounded 2.5 (Edge Rail spec, 2026-11-10). Open, the rail of tool icons slides in from the edge (`hoverIn`
/// opening, `collapse` closing, as the prototype's 64 pt slide and 0.9 scale) and the selected tool is named in a
/// yellow label. Everything is placed in window local, top left origin points.
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel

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
                Image(systemName: tool.symbol)
                    .font(.system(size: 19))
                    .foregroundStyle(tool == model.state.selected ? Self.yellow : Color.white.opacity(0.86))
                    .frame(width: rail.width, height: 40)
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

    /// The selected tool's name, trailing edge 10 pt left of the rail, centered on the tool; absent with no selection.
    @ViewBuilder
    private func label(open: Bool) -> some View {
        if open, let tool = model.state.selected, let index = model.state.tools.firstIndex(of: tool) {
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
