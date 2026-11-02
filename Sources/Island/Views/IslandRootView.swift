import SwiftUI
import UniformTypeIdentifiers
import IslandCore

struct IslandRootView: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let size = model.metrics.size(for: model.shapeKind)
        let corners = model.metrics.corners(for: model.shapeKind)
        let shape = IslandShape(top: corners.top, bottom: corners.bottom, topFlare: corners.topFlare)
        let cutout = IslandCutout(size: size, corners: corners)

        // Content lives in its own canvas-wide container (the Color.clear keeps its size fixed). IslandContent's
        // `.id` propagates to the nearest container, which inserts and removes the content with its transition;
        // with this container that is a view whose geometry never animates, so new content lands at its final,
        // centered spot at once, and the transition scales it about its own center. The clip sits on the
        // container, outside the transition, and is the island's shape at its current animated size on the same
        // midX, so the growing shape reveals the content from the middle and the shrinking one hides it there.
        let layerHeight = IslandMetrics.canvas.height - model.metrics.topInset
        VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                // The child circle (spec 4.4) sits behind the island, so it starts hidden under the island's right end
                // and splits out of it. It takes its own clicks and has its own hover scale; the island's hover scale
                // is the island's alone, so the circle never moves and its hit rect always matches what is drawn.
                ZStack(alignment: .topLeading) {
                    ForEach(model.childSlots) { slot in
                        ChildBubble(slot: slot, kind: model.placementKind(for: slot), model: model)
                    }
                }
                .frame(width: IslandMetrics.canvas.width, height: layerHeight, alignment: .topLeading)
                ZStack(alignment: .top) {
                    ZStack(alignment: .top) {
                        if let hex = model.glowHex, let glow = Color(hex: hex) {
                            // Reduce Motion holds it still.
                            GlowPulse(shape: shape, color: glow, paused: reduceMotion)
                        }
                        // Both fills are layered and the glass fades on the panel opening or closing: switching the
                        // fill with the target shape turned the still large, collapsing panel black for a moment.
                        let shadow = Color.black.opacity(model.shapeKind == .expanded ? 0.4 : 0)
                        shape
                            .fill(Color.black)
                            .shadow(color: shadow, radius: 20, y: 10)
                            .animation(IslandMotion.contentOut.animation) { $0.opacity(model.showsGlass ? 0 : 1) }
                        if model.glassPanel {
                            shape
                                .fill(.ultraThinMaterial)
                                .shadow(color: shadow, radius: 20, y: 10)
                                .animation(IslandMotion.contentOut.animation) { $0.opacity(model.showsGlass ? 1 : 0) }
                        }
                        if model.showsOutline {
                            shape.stroke(Color.white.opacity(0.14), lineWidth: 1)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    // Fallback drop target (saves to the tray), sized to the island's shape. SwiftUI backs each
                    // `.onDrop` with an AppKit view of the modified view's frame, stacked in z-order, so drops over
                    // plain content land here and the drop tiles drawn above (DropTargets.swift) win where they sit.
                    .onDrop(of: [.fileURL, .url, .image, .utf8PlainText], isTargeted: nil) { providers in
                        model.tray.accept(providers)
                    }
                    ZStack(alignment: .top) {
                        Color.clear
                        IslandContent(model: model)
                    }
                    .frame(width: IslandMetrics.canvas.width, height: layerHeight)
                    .clipShape(cutout)
                }
                .frame(width: IslandMetrics.canvas.width, height: layerHeight, alignment: .top)
                .contentShape(cutout)
                .gesture(pressGesture, including: model.shapeKind == .expanded || model.shapeKind == .captureCard
                    ? .subviews : .all)
                // The press gesture is invisible to VoiceOver. Collapsed, the island is one button that does what a
                // click does; open, it is a group of the panel's own controls.
                .accessibilityElement(children: collapsed ? .combine : .contain)
                .accessibilityLabel(accessibilityLabel)
                .accessibilityAddTraits(collapsed ? .isButton : [])
                .accessibilityAction { model.send(.click) }
                .scaleEffect(model.interactionScale, anchor: .top)
            }
            .frame(width: IslandMetrics.canvas.width, height: layerHeight, alignment: .topLeading)
            .padding(.top, model.metrics.topInset)
            Spacer(minLength: 0)
        }
        .frame(width: IslandMetrics.canvas.width, height: IslandMetrics.canvas.height, alignment: .top)
        .opacity(model.isHidden ? 0 : 1)
        .environment(\.colorScheme, .dark)
        .environment(\.islandNotch, model.metrics.notch)
    }

    /// The capture card and the panel have buttons of their own.
    private var collapsed: Bool { model.shapeKind != .expanded && model.shapeKind != .captureCard }

    private var accessibilityLabel: String {
        guard collapsed, let primary = model.primary else { return "Island" }
        let title = primary.kind == .nowPlaying ? model.media.nowPlaying?.title : nil
        return "Island, " + primary.spokenLabel(title: title)
    }

    private var pressGesture: some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { _ in model.setPressed(true) }
            .onEnded { value in
                model.setPressed(false)
                if hypot(value.translation.width, value.translation.height) < 6 { model.send(.click) }
            }
    }
}

/// A soft glow that breathes around the island. Only exists while something needs attention.
struct GlowPulse: View {
    let shape: IslandShape
    let color: Color
    /// Settings previews hold it still while their page is not on screen.
    var paused = false

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: paused)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            // Held still, it rests near the top of its breath rather than wherever the clock happened to be.
            let pulse = paused ? 0.75 : 0.45 + 0.35 * sin(t * 2 * .pi / 1.6)
            shape.fill(color).blur(radius: 10).opacity(pulse)
        }
    }
}
