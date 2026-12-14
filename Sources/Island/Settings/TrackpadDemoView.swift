import SwiftUI
import IslandCore

/// The Trackpad page's demo: a small flat trackpad outline where a finger presses and slides each enabled edge and
/// presses each enabled corner. It reads the live options, so the zones and the edge width follow the controls. With
/// Reduce Motion on it shows one still frame.
struct TrackpadDemoView: View {
    let options: TrackpadOptions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let script = TrackpadDemoScript(options: options)
        PreviewCard(label: "Trackpad") {
            if reduceMotion {
                TrackpadDemoCanvas(options: options, frame: script.staticFrame)
            } else {
                TimelineView(.animation) { timeline in
                    TrackpadDemoCanvas(options: options,
                                       frame: script.frame(at: timeline.date.timeIntervalSinceReferenceDate))
                }
            }
        }
    }
}

private struct TrackpadDemoCanvas: View {
    let options: TrackpadOptions
    let frame: TrackpadDemoFrame

    private static let corner: CGFloat = 14

    private func label(for move: TrackpadDemoMove) -> String {
        switch move {
        case .slide(.right): return "Volume"
        case .slide(.left): return "Brightness"
        case .press(.topLeft): return "Play/Pause"
        case .press(.topRight): return "Mute"
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let height = min(proxy.size.height - 28, (proxy.size.width - 28) / 1.6)
            let size = CGSize(width: height * 1.6, height: height)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                    .fill(.white.opacity(0.04))
                RoundedRectangle(cornerRadius: Self.corner, style: .continuous)
                    .strokeBorder(.white.opacity(0.3), lineWidth: 1.5)
                ForEach(Array(TrackpadDemoScript(options: options).moves.enumerated()), id: \.offset) { item in
                    zone(item.element, in: size)
                }
                finger(in: size)
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: Self.corner, style: .continuous))
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
        }
        .accessibilityHidden(true)
    }

    private func zone(_ move: TrackpadDemoMove, in size: CGSize) -> some View {
        let rect = TrackpadDemoScript.zoneRect(move, edgeWidth: options.edgeWidth)
        let active = frame.move == move && frame.visible
        let width = rect.width * size.width
        let zoneHeight = rect.height * size.height
        let isSlide: Bool = { if case .slide = move { return true } else { return false } }()
        return ZStack {
            Rectangle().fill(Color.accentColor.opacity(active ? 0.28 : 0.12))
            Text(label(for: move))
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.white.opacity(active ? 0.95 : 0.6))
                .lineLimit(1)
                .fixedSize()
                .rotationEffect(isSlide ? .degrees(move == .slide(.right) ? 90 : -90) : .zero)
        }
        .frame(width: width, height: zoneHeight)
        .offset(x: rect.x * size.width, y: (1 - rect.y - rect.height) * size.height)
    }

    @ViewBuilder
    private func finger(in size: CGSize) -> some View {
        if frame.visible {
            let radius: CGFloat = 9
            ZStack {
                Circle().fill(.white.opacity(0.9)).frame(width: radius, height: radius)
                Circle().trim(from: 0, to: frame.press)
                    .stroke(frame.armed ? Color.accentColor : .white.opacity(0.7),
                            style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .frame(width: radius * 2.4, height: radius * 2.4)
            }
            .position(x: frame.x * size.width, y: (1 - frame.y) * size.height)
        }
    }
}
