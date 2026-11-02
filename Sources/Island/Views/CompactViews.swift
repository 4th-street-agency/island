import SwiftUI
import IslandCore

/// Chooses the compact layout for an activity. Later tasks add cases above `default`.
struct CompactActivityView: View {
    let activity: LiveActivity
    @ObservedObject var model: AppModel
    @Environment(\.islandMetrics) private var islandMetrics

    var body: some View {
        let metrics = islandMetrics ?? model.metrics
        let height = metrics.capsuleHeight
        switch activity.kind {
        case .nowPlaying:
            MediaCompactView(media: model.media, height: height, tile: metrics.capsuleArtwork)
        case .hud:
            HUDCompactView(activity: activity, height: height)
        case .accessory where activity.presentation == .compact:
            AccessoryCompactView(activity: activity, height: height)
        default:
            GenericCompactView(activity: activity, height: height)
        }
    }
}

/// Symbol on the left, title in wide mode, the subtitle (or, without one, a progress ring) on the right. In notch
/// style the symbol and title take the left ear and the subtitle or ring the right one (`NotchEars`). An activity
/// with both (the timer, the break live activity) shows its value here and keeps the ring for its child circle.
struct GenericCompactView: View {
    let activity: LiveActivity
    let height: CGFloat

    var body: some View {
        NotchEars(spacing: 6, minGap: 4, leading: 3.5, trailing: 9, notchTrailing: 6) {
            HStack(spacing: 6) {
                if let symbol = activity.symbol {
                    Image(systemName: symbol)
                        .font(.system(size: height * 0.5, weight: .semibold))
                        .foregroundStyle(tint)
                        .frame(width: height - 7, height: height - 7)
                }
                if activity.presentation == .compactWide, let title = activity.title {
                    // Two cycles, then it rests: a meeting title shows for minutes (stress test 2026-10-30).
                    TickerText(text: title, canHide: activity.symbol != nil, cycles: 2)
                }
            }
        } right: {
            if let subtitle = activity.subtitle {
                Text(subtitle)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(tint)
                    .lineLimit(1)
            } else if let progress = activity.progress {
                ProgressRing(progress: progress, tint: tint)
                    .frame(width: height * 0.62, height: height * 0.62)
            }
        }
        .frame(maxHeight: .infinity)
    }

    private var tint: Color { activity.tintHex.flatMap { Color(hex: $0) } ?? .white }
}

struct ProgressRing: View {
    let progress: Double
    let tint: Color
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.02, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(IslandMotion.contentIn.animation, value: progress)
    }
}

/// A connected accessory: its visual on the left, one battery ring on the right that fills in on appear.
struct AccessoryCompactView: View {
    /// Isaac 2026-10-01: the art fits inside the capsule with a 15% inset, not edge to edge.
    static let artInset: CGFloat = 0.15
    let activity: LiveActivity
    let height: CGFloat
    /// Settings previews hold the spin still while their page is not on screen.
    var paused = false
    @State private var shown = 0.0

    var body: some View {
        NotchEars(spacing: 6, minGap: 4, leading: 5, trailing: 9) {
            if let video = activity.videoName {
                // Like iOS: the art sits at the leading end on the island's black with no tile, inset 15% from the
                // capsule's top, bottom and leading edge (banners keep their alpha; renders are cropped to the device).
                AccessoryVideoView(name: video, fallbackSymbol: activity.symbol ?? "headphones",
                                   height: height * (1 - 2 * Self.artInset), paused: paused)
                    .padding(.leading, height * Self.artInset)
            } else {
                Image(systemName: activity.symbol ?? "headphones")
                    .font(.system(size: height * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: height - 7, height: height - 7)
            }
        } right: {
            // The ring waits for the battery level; once known it fills in with the percentage inside it.
            if let progress = activity.progress {
                ZStack {
                    ProgressRing(progress: shown, tint: tint)
                    Text("\(Int((progress * 100).rounded()))")
                        .font(.system(size: height * 0.62 * 0.4, weight: .bold).monospacedDigit())
                        .foregroundStyle(tint)
                        .minimumScaleFactor(0.7)
                        .lineLimit(1)
                }
                .frame(width: height * 0.62, height: height * 0.62)
                .transition(.opacity)
            }
        }
        .frame(maxHeight: .infinity)
        .help(activity.title.map { "\($0), \(activity.subtitle ?? "")" } ?? "")
        .onAppear {
            withAnimation(IslandMotion.contentIn.animation.delay(0.15)) { shown = activity.progress ?? 0 }
        }
        .onChange(of: activity.progress) { _, value in shown = value ?? 0 }
    }

    private var tint: Color { activity.tintHex.flatMap { Color(hex: $0) } ?? .green }
}
