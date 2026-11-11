import SwiftUI
import IslandCore

/// The rail window's content. The handle is always drawn: black with a 1 pt outline at 16% white and the left
/// end fully rounded and its top and bottom ends sloping out into the screen edge (Edge Rail spec, 2026-11-10;
/// slope per Isaac 2026-11-10). Open, the rail of tool icons slides in from the edge (`hoverIn`
/// opening, `collapse` closing, as the prototype's 64 pt slide and 0.9 scale) and the selected tool is named in a
/// yellow label. Everything is placed in window local, top left origin points. On the left edge (Isaac 2026-11-11)
/// the tab, the slides and the scale anchors mirror, always toward and away from the screen edge the rail lives on.
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel
    @ObservedObject var app: AppModel

    var body: some View {
        let bounds = model.metrics.handleBounds
        let open = model.state.isOpen
        ZStack(alignment: .topLeading) {
            EdgeRailTab()
                .frame(width: bounds.width, height: bounds.height)
                .scaleEffect(x: model.metrics.side == .left ? -1 : 1, y: 1)
                .offset(x: bounds.minX, y: bounds.minY)
                // While a floating copy is dragged or snapping, this one waits out of sight.
                .opacity(model.tabHidden ? 0 : 1)
            rail(open: open)
            card
            EdgeRailLabel(model: model, shown: open && cardTool == nil)
        }
        .frame(width: EdgeRailMetrics.width, height: model.metrics.height, alignment: .topLeading)
        // Hidden as the island is (`IslandRootView`); the controller has already closed the rail and stops the dwell.
        .opacity(model.hidden ? 0 : 1)
    }

    private static let yellow = Color(hex: "#FFD60A") ?? .yellow

    /// The screen edge the rail lives on, for the scale anchors.
    private var edge: UnitPoint { model.metrics.side == .left ? .leading : .trailing }

    /// 44 wide, black, fully rounded, 1 pt outline at 12% white; one 40 pt row per tool.
    private func rail(open: Bool) -> some View {
        let rail = model.metrics.rail
        // Closed, it waits 64 pt out toward the screen edge.
        let tucked: CGFloat = model.metrics.side == .left ? -64 : 64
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
        .scaleEffect(open ? 1 : 0.9, anchor: edge)
        .offset(x: rail.minX + (open ? 0 : tucked), y: rail.minY)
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
        .scaleEffect(cardTool == nil ? 0.9 : 1, anchor: edge)
        .opacity(cardTool == nil ? 0 : 1)
        .animation(cardTool == nil ? IslandMotion.collapse.animation : IslandMotion.expand.animation, value: cardTool)
    }

    private var cardTool: EdgeRailTool? {
        if case .card(let tool) = model.state.phase { return tool }
        return nil
    }
}

/// The selected tool's name, trailing edge 10 pt left of the rail (leading edge 10 pt right of it on the left edge,
/// Isaac 2026-11-11), centered on the tool (Edge Rail spec, 2026-11-10;
/// entry animation per Isaac 2026-11-10). It stays in the tree once a tool has been selected and is only shown or
/// hidden, so it can leave as well as arrive. It appears from 10 pt toward the rail at 0.92 scale from its trailing
/// edge on `hoverIn`, glides to the next tool on `peekOpen` with its backing following the new name's width while
/// the old name fades out in 0.08 s, and tucks back on `collapse` with the rail. Reduce Motion keeps opacity only.
/// Where it rests, and so its hit area in `EdgeRailController`, is the same as before.
private struct EdgeRailLabel: View {
    @ObservedObject var model: EdgeRailModel
    /// The rail is open with no card: the label may be seen.
    let shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The tool whose name is drawn and whose row it sits on. Follows `selected` with animation only once the label has
    /// settled in; on appearing it is set at once so the label never glides in from the previous session's tool.
    @State private var drawn: EdgeRailTool?
    /// The label has been shown and not yet left: a change of tool may glide.
    @State private var settled = false

    private static let yellow = Color(hex: "#FFD60A") ?? .yellow
    private static let slide: CGFloat = 10

    private func sync(_ tool: EdgeRailTool?) {
        var plain = Transaction(); plain.disablesAnimations = true
        withTransaction(plain) { drawn = tool }
    }

    var body: some View {
        content
            .onChange(of: model.state.selected) { _, tool in
                guard let tool else { return }
                // Reduce Motion: no glide, the names cross-fade in place of it (opacity only).
                if settled, shown, !reduceMotion {
                    withAnimation(IslandMotion.peekOpen.animation) { drawn = tool }
                } else {
                    sync(tool)
                }
            }
            .onChange(of: shown) { _, now in
                if now { sync(model.state.selected ?? drawn) }
                settled = now
            }
    }

    @ViewBuilder
    private var content: some View {
        // Opening with nothing selected shows no label rather than the previous tool's name.
        let tool = (shown && model.state.selected == nil) ? nil : (drawn ?? model.state.selected)
        if let tool, let index = model.state.tools.firstIndex(of: tool) {
            let anchor = model.metrics.labelCenter(for: index)
            let moves = shown || reduceMotion
            // On the left edge the label grows rightward from its leading edge and slides from the left.
            let left = model.metrics.side == .left
            let rail: UnitPoint = left ? .leading : .trailing
            let align: Alignment = left ? .leading : .trailing
            // The hidden copy sizes the backing, which therefore animates its width when the name changes.
            name(tool).opacity(0)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Color.black.opacity(0.42)))
                .overlay(alignment: align) {
                    name(tool)
                        .id(tool)
                        .transition(.asymmetric(
                            insertion: .opacity.animation(.easeOut(duration: 0.14).delay(0.03)),
                            removal: .opacity.animation(.easeOut(duration: 0.08))))
                }
                .scaleEffect(moves ? 1 : 0.92, anchor: rail)
                .offset(x: moves ? 0 : (left ? -Self.slide : Self.slide))
                .opacity(shown ? 1 : 0)
                .frame(width: left ? EdgeRailMetrics.width - anchor.x : anchor.x, height: 40, alignment: align)
                .offset(x: left ? anchor.x : 0, y: anchor.y - 20)
                .allowsHitTesting(false)
                // Same render and same springs as the rail, so the label leaves with it.
                .animation(shown ? IslandMotion.hoverIn.animation : IslandMotion.collapse.animation, value: shown)
        }
    }

    private func name(_ tool: EdgeRailTool) -> some View {
        Text(tool.title.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(Self.yellow)
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
    }
}
