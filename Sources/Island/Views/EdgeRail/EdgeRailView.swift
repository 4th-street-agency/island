import SwiftUI
import IslandCore

/// The rail window's content (rail rings design, 2026-11-13). The rail is one black `EdgeRailShape` 36 wide and flush
/// with the screen edge, always drawn: at rest its body holds the ring rows; open, the same shape grows downward from a
/// top that never moves, so the rings stay put, and the divider and the tool rows sharpen in below them. The selected
/// tool is named in a yellow label and its card opens beside the rail. Everything is placed in window local, top left
/// origin points. On the left edge (Isaac 2026-11-11) the shape, the label and the card mirror, always toward and away
/// from the screen edge the rail lives on. With Reduce Motion nothing springs or grows: the open rail fades in over the
/// rest rail at full size, and the card fades, as the island's content does (`Transitions`). Increase Contrast
/// strengthens every outline (`EdgeRailInk`; stress test 2026-11-11).
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel
    /// Handed to the card, which observes it itself: the rail does not redraw on every publish (step 2 ledger minor).
    let app: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityDifferentiateWithoutColor) private var withoutColor
    /// The body the shape draws, moved to `target`'s on the rail's springs by `grow`. Nil until the view appears.
    @State private var drawnBody: CGFloat?
    /// How far the shape is pushed toward the screen edge, moved with the body (rail tab mode, 2026-11-17): the tab's
    /// 31 at rest, 0 open, and the whole 36 at rest while the rail is away (edge trigger). Nil until the view appears.
    @State private var drawnPeek: CGFloat?

    /// What the shape's body should be: the open body while the rail is open, else the rest body.
    private struct Target: Equatable {
        var open: Bool
        var body: CGFloat
        var peek: CGFloat
        /// Opened away from its rest place (edge trigger, 2026-11-17).
        var away: Bool
    }

    private var target: Target {
        let open = model.state.isOpen
        return Target(open: open, body: open ? model.metrics.openBodyHeight : model.metrics.restBodyHeight,
                      peek: open ? 0 : model.metrics.peek, away: model.metrics.away)
    }

    var body: some View {
        let metrics = model.metrics
        let open = model.state.isOpen
        ZStack(alignment: .topLeading) {
            // At the shape's own origin, pushed `drawnPeek` toward the edge, and cut off at the window's edge (rail tab
            // mode, 2026-11-17). With Reduce Motion the push is the rest copy's own (`rail(open:)`).
            rail(open: open)
                .offset(x: metrics.shapeOrigin.x + (reduceMotion ? 0 : peekOffset(drawnPeek ?? target.peek)),
                        y: metrics.shapeOrigin.y)
                .frame(width: EdgeRailMetrics.width, height: metrics.height, alignment: .topLeading)
                .clipped()
                // The rest rail and a rail opened away from it are drawn as two copies (edge trigger, 2026-11-17): the
                // rest copy goes at once when the rail goes away, hidden past the edge, and fades back in on `hoverIn`
                // once the away rail has slid back into the edge and been put back.
                .id(metrics.away)
                .transition(.asymmetric(insertion: metrics.away ? .identity : .opacity.animation(IslandMotion.hoverIn.animation),
                                        removal: .identity))
            card
            EdgeRailLabel(model: model, shown: open && cardTool == nil)
                // The rail's buttons already carry the names.
                .accessibilityHidden(true)
        }
        // While a floating copy is dragged or snapping, this one waits out of sight, and an open rail, its label and
        // its card lifted with it are gone in that same frame (controller ruling on Task 4, 2026-11-16).
        .opacity(model.tabHidden ? 0 : 1)
        .frame(width: EdgeRailMetrics.width, height: metrics.height, alignment: .topLeading)
        // Hidden as the island is (`IslandRootView`); the controller has already closed the rail and stops the dwell.
        .opacity(model.hidden ? 0 : 1)
        .accessibilityHidden(model.hidden)
        .onAppear {
            drawnBody = target.body
            drawnPeek = target.peek
        }
        .onChange(of: target) { old, new in grow(from: old, to: new) }
    }

    /// Moves the drawn body to `new`'s (rail rings design, 2026-11-13). Opening grows on `railOpen`; closing shrinks on
    /// `railClose` once the tools have faded (`EdgeRailMotion.shrinkDelay`); a ring coming at rest grows on `railOpen`
    /// at once, and a ring going shrinks on `railClose` once it has faded, as the tools do (`ringMotion`). With Reduce
    /// Motion the body is set plainly: nothing grows. So it is while the rail is lifted: a hold closes an open rail at
    /// once, with no close animation, and the floating copy shows the rest rail (controller ruling on Task 4,
    /// 2026-11-16). So it is when the rail goes away from its rest place or is put back (edge trigger, 2026-11-17): the
    /// away rail starts fully past the edge, peek 36, and slides out as it grows and back in on the close; the rest
    /// copy comes back where it was, faded in rather than slid (`body`).
    private func grow(from old: Target, to new: Target) {
        guard !reduceMotion, !model.tabHidden, old.away == new.away else {
            var plain = Transaction()
            plain.disablesAnimations = true
            withTransaction(plain) {
                drawnBody = new.body
                drawnPeek = new.peek
            }
            return
        }
        let animation: Animation
        if old.open != new.open {
            animation = new.open ? IslandMotion.railOpen.animation
                                 : IslandMotion.railClose.animation.delay(EdgeRailMotion.shrinkDelay)
        } else {
            animation = Self.restMotion(growing: new.body >= old.body)
        }
        withAnimation(animation) {
            drawnBody = new.body
            drawnPeek = new.peek
        }
    }

    /// The body's animation for a ring coming (growing) or going at rest.
    private static func restMotion(growing: Bool) -> Animation {
        growing ? IslandMotion.railOpen.animation : IslandMotion.railClose.animation.delay(EdgeRailMotion.shrinkDelay)
    }

    /// How the ring rows move when the rings change at rest: with the body (`restMotion`). The rest body has its new
    /// height in the render the rings change in, while the drawn body still has its old one, which tells growing from
    /// shrinking. Nil with Reduce Motion or while the rail is lifted: the rows move at once, as the body does.
    private var ringMotion: Animation? {
        guard !reduceMotion, !model.tabHidden else { return nil }
        let rest = model.metrics.restBodyHeight
        return Self.restMotion(growing: rest >= (drawnBody ?? rest))
    }

    /// A push of `peek` toward the screen edge: right on the right edge, left on the left.
    private func peekOffset(_ peek: CGFloat) -> CGFloat { model.metrics.side == .left ? -peek : peek }

    /// The edge this rail lives on, for the card's scale anchor.
    private var edge: UnitPoint { model.metrics.side == .left ? .leading : .trailing }

    /// The rail in its own frame at `shapeOrigin` (`restRail`'s origin with the rings on), 36 wide and as tall as the
    /// open rail: the rest rail with its rings, the divider and the tool rows over it. With Reduce Motion the rest
    /// rail stays as drawn and a second copy at the open size, carrying the divider and the tools, fades in over it in
    /// `reducedMotionDuration` and out the same way.
    private func rail(open: Bool) -> some View {
        let metrics = model.metrics
        let rings = model.restRings
        let voiceOver = EdgeRailRestRail.VoiceOver(
            railShown: !open && !model.tabHidden && !model.metrics.concealed,
            onRail: { model.onTabActivate?() },
            onRing: { tool in model.onRingActivate?(tool) })
        return ZStack(alignment: .topLeading) {
            if reduceMotion {
                EdgeRailRestRail(rings: rings, restBody: metrics.restBodyHeight, side: metrics.side, voiceOver: voiceOver,
                                 tab: metrics.tabbed)
                    .offset(x: peekOffset(metrics.peek))
                ZStack(alignment: .topLeading) {
                    EdgeRailRestRail(rings: rings, restBody: metrics.openBodyHeight, side: metrics.side)
                    tools(open: open, animated: false)
                }
                .opacity(open ? 1 : 0)
                .animation(.easeInOut(duration: IslandMotion.reducedMotionDuration), value: open)
            } else {
                EdgeRailRestRail(rings: rings, restBody: drawnBody ?? target.body, side: metrics.side,
                                 voiceOver: voiceOver, ringMotion: ringMotion, tab: metrics.tabbed)
                tools(open: open, animated: true)
            }
        }
        .frame(width: EdgeRailMetrics.railWidth,
               height: 2 * EdgeRailMetrics.shoulder + max(metrics.openBodyHeight, metrics.restBodyHeight),
               alignment: .topLeading)
    }

    /// The divider (#3A3A3C, only with rings) and one 36 pt row per tool below the ring rows, at `divider` and
    /// `rowFrame` in the rail's own frame. Each tool is its 16 pt symbol, white, or yellow for the selected tool; the
    /// tool whose card is open is the selected one for VoiceOver, and with Differentiate Without Color the yellow icon
    /// also sits on a disc. Closed, they take no clicks and let them through to the rest rail (fix round 1, 2026-11-11).
    private func tools(open: Bool, animated: Bool) -> some View {
        let metrics = model.metrics
        // The rows are laid out from the shape's top left, which is the tab's only with the rings on.
        let rail = CGRect(origin: metrics.shapeOrigin, size: .zero)
        let tools = model.state.tools
        let ringCount = min(metrics.layout.ringCount, tools.count)
        return ZStack(alignment: .topLeading) {
            if let divider = metrics.divider {
                Rectangle()
                    .fill(Self.dividerColor)
                    .frame(width: divider.width, height: divider.height)
                    .modifier(EdgeRailSharpen(shown: open, delay: EdgeRailMotion.dividerIn, animated: animated))
                    .offset(x: divider.minX - rail.minX, y: divider.minY - rail.minY)
                    .accessibilityHidden(true)
            }
            ForEach(Array(tools.enumerated().dropFirst(ringCount)), id: \.element) { index, tool in
                let selected = tool == model.state.selected
                let row = metrics.rowFrame(index)
                Button { model.onToolClick?(tool) } label: {
                    Image(systemName: tool.symbol)
                        .font(.system(size: 16))
                        .foregroundStyle(selected ? EdgeRailInk.yellow : Color.white)
                        .frame(width: row.width, height: row.height)
                        .background {
                            if selected, withoutColor { Circle().fill(Color.white.opacity(0.18)).frame(width: 30, height: 30) }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .modifier(EdgeRailSharpen(shown: open, delay: EdgeRailMotion.toolDelay(index - ringCount),
                                          animated: animated))
                .offset(x: row.minX - rail.minX, y: row.minY - rail.minY)
                .accessibilityLabel(tool.title)
                .accessibilityAddTraits(tool == cardTool ? .isSelected : [])
            }
        }
        .frame(width: EdgeRailMetrics.railWidth, height: 2 * EdgeRailMetrics.shoulder + metrics.openBodyHeight,
               alignment: .topLeading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Island tools")
        .accessibilityHidden(!open)
        .allowsHitTesting(open)
    }

    private static let dividerColor = Color(hex: EdgeRailMetrics.dividerColorHex) ?? .gray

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
                    // An open Agents card grows for a permission prompt and shrinks back (Isaac 2026-12-22: "build both
                    // with the menu bar change").
                    .animation(IslandMotion.contentIn.animation, value: model.cardHeight)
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

/// How the divider and a tool row come and go (rail rings design, 2026-11-13; curves from Isaac's approved prototype):
/// in, they sharpen once the shape is mostly there, each after its `delay` from the start of the growth, opacity 0 to 1
/// (0.24 s ease out), scale `contentScale` to 1 (0.4 s, a fast start easing long into place) and blur `contentBlur` to
/// 0 (0.26 s ease out); out, all together and at once, ease in over `toolsOut`, before the body shrinks. Not animated
/// (Reduce Motion) they are simply shown, inside the copy that fades.
private struct EdgeRailSharpen: ViewModifier {
    let shown: Bool
    let delay: TimeInterval
    let animated: Bool

    private static let out = Animation.easeIn(duration: EdgeRailMotion.toolsOut)

    func body(content: Content) -> some View {
        if animated {
            content
                .animation(shown ? .timingCurve(0.25, 1, 0.5, 1, duration: 0.4).delay(delay) : Self.out) {
                    $0.scaleEffect(shown ? 1 : EdgeRailMotion.contentScale)
                }
                .animation(shown ? .easeOut(duration: 0.26).delay(delay) : Self.out) {
                    $0.blur(radius: shown ? 0 : EdgeRailMotion.contentBlur)
                }
                .animation(shown ? .easeOut(duration: 0.24).delay(delay) : Self.out) {
                    $0.opacity(shown ? 1 : 0)
                }
        } else {
            content
        }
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
        Text(tool.title.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.2)
            .foregroundStyle(EdgeRailInk.yellow)
            .lineLimit(1)
            .fixedSize()
            .padding(.vertical, 3)
            .padding(.horizontal, 8)
    }
}

/// The rail's colours that answer to the accessibility settings (stress test 2026-11-11, Isaac 2026-11-11). The rail
/// and the card are opaque black, so only the label's backing and the outlines change.
enum EdgeRailInk {
    static let yellow = Color(hex: "#FFD60A") ?? .yellow

    /// The rail's and the card's 1 pt outline: 12% white, 50% (above 5:1 on black) with Increase Contrast (rail rings
    /// design, 2026-11-13, for the rail's hairline).
    static func outline(_ contrast: ColorSchemeContrast) -> Color {
        .white.opacity(contrast == .increased ? 0.5 : 0.12)
    }

    /// The label's backing. At 72% black the yellow 11 pt name is about 6.5:1 even over white (the prototype's 42%
    /// gave under 3:1); 92% with Increase Contrast or Reduce Transparency, about 13:1.
    static func labelBacking(_ contrast: ColorSchemeContrast, reduceTransparency: Bool) -> Color {
        .black.opacity(contrast == .increased || reduceTransparency ? 0.92 : 0.72)
    }
}
