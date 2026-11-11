import SwiftUI
import IslandCore

/// The rail window's content. The handle is always drawn: black with a light hairline and the left end fully rounded
/// and its top and bottom ends sloping out into the screen edge (Edge Rail spec, 2026-11-10; slope per Isaac
/// 2026-11-10). Open, the rail of tool icons slides in from the edge (`hoverIn` opening, `collapse` closing, as the
/// prototype's 64 pt slide and 0.9 scale) and the selected tool is named in a yellow label. Everything is placed in
/// window local, top left origin points. On the left edge (Isaac 2026-11-11) the tab, the slides and the scale anchors
/// mirror, always toward and away from the screen edge the rail lives on. At rest the live activities and notices sit
/// as chips above and below the tab (`EdgeChipLayer`; hover names one in the label, a click opens its card). With Reduce Motion the rail and the card
/// only fade, as the island's content does (`Transitions`), and Increase Contrast strengthens every outline
/// (`EdgeRailInk`; stress test 2026-11-11).
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel
    /// Handed to the card, which observes it itself: the rail does not redraw on every publish (step 2 ledger minor).
    let app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor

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
                // The only way into the rail without a pointer (stress test 2026-11-11).
                .accessibilityElement()
                .accessibilityLabel("Island")
                .accessibilityHint("Shows the Island tools")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { model.onTabActivate?() }
                .accessibilityHidden(open || model.tabHidden)
            chipLayer
            rail(open: open)
            card
            EdgeRailLabel(model: model, shown: open && cardTool == nil)
                // The rail's buttons already carry the names.
                .accessibilityHidden(true)
        }
        .frame(width: EdgeRailMetrics.width, height: model.metrics.height, alignment: .topLeading)
        // Hidden as the island is (`IslandRootView`); the controller has already closed the rail and stops the dwell.
        .opacity(model.hidden ? 0 : 1)
        .accessibilityHidden(model.hidden)
    }

    /// The chips above and below the tab (Edge Rail step 3, 2026-11-11), in a layer that observes only the chips.
    private var chipLayer: some View {
        EdgeChipLayer(store: model.chipStore, metrics: model.metrics, hidden: model.state.isOpen || model.tabHidden,
                      onClick: { model.onChipClick?($0) })
    }

    /// The screen edge the rail lives on, for the scale anchors.
    private var edge: UnitPoint { model.metrics.side == .left ? .leading : .trailing }

    /// 44 wide, black, fully rounded, 1 pt outline at 12% white; one 40 pt row per tool. The tool whose card is open
    /// is the selected one for VoiceOver; with Differentiate Without Color the yellow icon also sits on a disc.
    private func rail(open: Bool) -> some View {
        let rail = model.metrics.rail
        // Closed, it waits 64 pt out toward the screen edge; with Reduce Motion it fades in place.
        let tucked: CGFloat = reduceMotion ? 0 : (model.metrics.side == .left ? -64 : 64)
        let tools = model.state.tools
        return VStack(spacing: 0) {
            ForEach(tools, id: \.self) { tool in
                let selected = tool == model.state.selected
                Button { model.onToolClick?(tool) } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 19))
                        .foregroundStyle(selected ? EdgeRailInk.yellow : Color.white.opacity(0.86))
                        .frame(width: rail.width, height: 40)
                        .background {
                            if selected, withoutColor { Circle().fill(Color.white.opacity(0.18)).frame(width: 34, height: 34) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(tool == cardTool ? .isSelected : [])
            }
        }
        .padding(.vertical, 12)
        .frame(width: rail.width, height: rail.height)
        // One shape for the fill and the outline, so the ends match exactly (step 2 ledger minor).
        .background(Capsule(style: .continuous).fill(Color.black))
        .overlay(Capsule(style: .continuous).strokeBorder(EdgeRailInk.outline(contrast), lineWidth: 1))
        .scaleEffect(open || reduceMotion ? 1 : 0.9, anchor: edge)
        .offset(x: rail.minX + (open ? 0 : tucked), y: rail.minY)
        .opacity(open ? 1 : 0)
        .animation(open ? IslandMotion.hoverIn.animation : IslandMotion.collapse.animation, value: open)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Island tools")
        .accessibilityHidden(!open)
        // Closed or closing it sits over the chips and must not take their clicks (fix round 1, 2026-11-11).
        .allowsHitTesting(open)
    }

    /// The open card, 12 left of the rail beside its tool. It grows in from the rail with `expand`, swaps its page with
    /// `contentIn` / `contentOut` when another tool is clicked, and leaves with `collapse`; with Reduce Motion it fades
    /// in place.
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
        .scaleEffect(cardTool == nil && !reduceMotion ? 0.9 : 1, anchor: edge)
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
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// The tool whose name is drawn and whose row it sits on. Follows `selected` with animation only once the label has
    /// settled in; on appearing it is set at once so the label never glides in from the previous session's tool.
    @State private var drawn: EdgeRailTool?
    /// The label has been shown and not yet left: a change of tool may glide.
    @State private var settled = false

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
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(EdgeRailInk.labelBacking(contrast, reduceTransparency: reduceTransparency)))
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
        EdgeLabelText(text: tool.title).fixedSize()
    }
}

/// The label's type: 11 pt semibold, tracked, uppercase, in the rail's yellow, one line unless `lines` says more, padded 3 by 8. Shared by the
/// tool label and the chips' label so both read the same.
private struct EdgeLabelText: View {
    let text: String
    var lines = 1

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(EdgeRailInk.yellow)
            .lineLimit(lines)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
    }
}

/// The chips above and below the tab (Edge Rail step 3, 2026-11-11). Each slides in from the screen edge on `peekOpen`
/// and out on `peekClose`, or only fades with Reduce Motion (which also drops the spring from slot changes). While the
/// rail is open or the tab is lifted for a drag they fade out and take no clicks. Each is a button named by its text,
/// in the group VoiceOver reads as the Island tools. Resting the pointer on one (read by the controller, which also
/// takes the mouse for the window there) shows its text in a label beside it, toward the screen, in the rail label's
/// look and slide; a click opens its card. Observes `EdgeChipStore` only, so a ticking timer chip redraws just this
/// layer (Task 3 review, 2026-11-11).
private struct EdgeChipLayer: View {
    @ObservedObject var store: EdgeChipStore
    let metrics: EdgeRailMetrics
    /// The rail is open or the tab is lifted.
    let hidden: Bool
    let onClick: (EdgeChip) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var slotAnimation: Animation { reduceMotion ? .easeOut(duration: 0.14) : IslandMotion.peekOpen.animation }

    var body: some View {
        let lists = store.lists
        let frames = metrics.chipFrames(above: lists.above.map(\.isNotice), below: lists.below.map(\.isNotice))
        let shown = Array(zip(lists.above, frames.above)) + Array(zip(lists.below, frames.below))
        // Out past the edge by the chip's width and its 10 pt inset, so it starts fully off screen.
        let out: CGFloat = metrics.side == .left ? -50 : 50
        ZStack(alignment: .topLeading) {
            ForEach(shown, id: \.0.id) { chip, frame in
                Button { onClick(chip) } label: {
                    EdgeChipView(chip: chip)
                        .frame(width: frame.width, height: frame.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(chip.spokenLabel)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onClick(chip) }
                .offset(x: frame.minX, y: frame.minY)
                .transition(reduceMotion
                    ? .opacity
                    : .asymmetric(insertion: .offset(x: out).animation(IslandMotion.peekOpen.animation),
                                  removal: .offset(x: out).animation(IslandMotion.peekClose.animation)))
            }
            if let hovered = store.hoveredID, !hidden, let entry = shown.first(where: { $0.0.id == hovered }) {
                label(entry.0.text, beside: entry.1)
            }
        }
        .frame(width: EdgeRailMetrics.width, height: metrics.height, alignment: .topLeading)
        .animation(slotAnimation, value: shown.map(\.0.id))
        .animation(store.hoveredID == nil ? IslandMotion.collapse.animation : IslandMotion.hoverIn.animation,
                   value: store.hoveredID)
        // Only the opacity animates with `hidden`, so a metrics change on a tab drop does not glide the chips.
        .animation(.easeOut(duration: 0.14)) { $0.opacity(hidden ? 0 : 1) }
        .allowsHitTesting(!hidden)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Island tools")
        .accessibilityHidden(hidden || shown.isEmpty)
    }

    /// The chip's text in the rail label's pill, 10 pt toward the screen from the chip (leading edge 10 pt right of it
    /// on the left edge), centred on it. It appears from 10 pt toward the chip at 0.92 scale from the chip's side, as
    /// the tool label does, or only fades with Reduce Motion. It takes no clicks.
    private func label(_ text: String, beside frame: CGRect) -> some View {
        let left = metrics.side == .left
        // The tool label's gap from what it names.
        let gap: CGFloat = 10
        let x = left ? frame.maxX + gap : 0
        let room = left ? EdgeRailMetrics.width - x : frame.minX - gap
        // Wraps to two lines before it truncates, so a long agent text still reads in full where it fits.
        return EdgeLabelText(text: text, lines: 2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(EdgeRailInk.labelBacking(contrast, reduceTransparency: reduceTransparency)))
            .frame(width: max(room, 0), height: 60, alignment: left ? .leading : .trailing)
            .offset(x: x, y: frame.midY - 30)
            .allowsHitTesting(false)
            // Spoken as the chip's own name already.
            .accessibilityHidden(true)
            .transition(reduceMotion
                ? .opacity
                : .asymmetric(insertion: .offset(x: left ? -10 : 10)
                                .combined(with: .scale(scale: 0.92, anchor: left ? .leading : .trailing))
                                .combined(with: .opacity),
                              removal: .opacity))
    }
}

/// The rail's colours that answer to the accessibility settings (stress test 2026-11-11, Isaac 2026-11-11). The rail,
/// card and tab are opaque black, so only the label's backing and the outlines change.
enum EdgeRailInk {
    static let yellow = Color(hex: "#FFD60A") ?? .yellow

    /// The rail's and the card's 1 pt outline: 12% white, 50% (above 5:1 on black) with Increase Contrast.
    static func outline(_ contrast: ColorSchemeContrast) -> Color {
        .white.opacity(contrast == .increased ? 0.5 : 0.12)
    }

    /// The tab's hairline: light enough to find the black tab on dark content (36% white is 3:1 on black), and 70%
    /// with Increase Contrast.
    static func tabOutline(_ contrast: ColorSchemeContrast) -> Color {
        .white.opacity(contrast == .increased ? 0.7 : 0.36)
    }

    static func tabOutlineWidth(_ contrast: ColorSchemeContrast) -> CGFloat { contrast == .increased ? 1.5 : 1 }

    /// The label's backing. At 72% black the yellow 11 pt name is about 6.5:1 even over white (the prototype's 42%
    /// gave under 3:1); 92% with Increase Contrast or Reduce Transparency, about 13:1.
    static func labelBacking(_ contrast: ColorSchemeContrast, reduceTransparency: Bool) -> Color {
        .black.opacity(contrast == .increased || reduceTransparency ? 0.92 : 0.72)
    }
}
