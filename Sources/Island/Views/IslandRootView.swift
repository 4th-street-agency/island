import SwiftUI
import UniformTypeIdentifiers
import IslandCore

struct IslandRootView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let size = model.metrics.size(for: model.shapeKind)
        let corners = model.metrics.corners(for: model.shapeKind)
        let shape = IslandShape(top: corners.top, bottom: corners.bottom)

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if let hex = model.glowHex, let glow = Color(hex: hex) {
                    GlowPulse(shape: shape, color: glow)
                }
                shape
                    .fill(model.usesGlass ? AnyShapeStyle(.ultraThinMaterial) : AnyShapeStyle(Color.black))
                    .shadow(color: .black.opacity(model.shapeKind == .expanded ? 0.4 : 0), radius: 20, y: 10)
                if model.showsOutline {
                    shape.stroke(Color.white.opacity(0.14), lineWidth: 1)
                }
                IslandContent(model: model)
                    .clipShape(shape)
            }
            .frame(width: size.width, height: size.height)
            .contentShape(shape)
            .onDrop(of: [.fileURL, .url, .image, .utf8PlainText], isTargeted: nil) { providers in
                model.tray.accept(providers)
            }
            .gesture(pressGesture, including: model.shapeKind == .expanded ? .subviews : .all)
            .scaleEffect(model.interactionScale, anchor: .top)
            .padding(.top, model.metrics.topInset)
            Spacer(minLength: 0)
        }
        .frame(width: IslandMetrics.canvas.width, height: IslandMetrics.canvas.height, alignment: .top)
        .opacity(model.isUserHidden || model.isHiddenForFullScreen ? 0 : 1)
        .environment(\.colorScheme, .dark)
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

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let pulse = 0.45 + 0.35 * sin(t * 2 * .pi / 1.6)
            shape.fill(color).blur(radius: 10).opacity(pulse)
        }
    }
}
