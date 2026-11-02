import SwiftUI
import IslandCore

/// A notification for a moment, as a one-line extended pill at capsule height (2026-10-01: drop-downs reached
/// too far down). Floating: tinted symbol and title on the left, the subtitle in 60% white on the right, the subtitle
/// truncating before the title; the pill fits them (2026-10-02). Notch style: symbol and title in the left ear, subtitle in the right ear (`NotchEars`).
struct PeekView: View {
    let activity: LiveActivity
    @ObservedObject var model: AppModel
    @Environment(\.islandNotch) private var notch
    @Environment(\.islandMetrics) private var islandMetrics

    var body: some View {
        Group {
            if notch == nil {
                // Title on the left, the subtitle on the right; the pill fits the two (`contentWidth(of:metrics:)`),
                // so the space between them only grows at the narrowest pill.
                HStack(spacing: 0) {
                    HStack(spacing: 6) {
                        leading
                        title.layoutPriority(1)
                    }
                    .layoutPriority(1)
                    if activity.subtitle?.isEmpty == false {
                        Spacer(minLength: 6)
                        subtitle
                    }
                }
                .padding(.leading, leadingInset)
                .padding(.trailing, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                NotchEars(leading: leadingInset, trailing: 9, notchTrailing: 6) {
                    HStack(spacing: 6) {
                        leading
                        title
                    }
                } right: {
                    subtitle
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    /// The island window's own screen; the model's in the Settings previews.
    private var metrics: IslandMetrics { islandMetrics ?? model.metrics }
    private var height: CGFloat { metrics.capsuleHeight }

    /// The floating layout's natural width for `activity`: leading inset, symbol or artwork, title, subtitle and the
    /// trailing padding, as `body` lays them out (the pill fits it, `IslandMetrics.floatingPeekWidth`).
    static func contentWidth(of activity: LiveActivity, metrics: IslandMetrics) -> CGFloat {
        let height = metrics.capsuleHeight
        let tile = metrics.capsuleArtwork
        let leading = activity.kind == .nowPlaying ? tile.leading + tile.size : 3.5 + (height - 7)
        func width(_ text: String?, _ font: NSFont) -> CGFloat? {
            guard let text, !text.isEmpty else { return nil }
            return ceil((text as NSString).size(withAttributes: [.font: font]).width)
        }
        let parts = [width(activity.title, .systemFont(ofSize: 12, weight: .semibold)),
                     width(activity.subtitle, .systemFont(ofSize: 12))].compactMap { $0 }
        // 6 pt of HStack spacing before each text, 10 pt trailing, and 2 pt so the text never meets the edge.
        return leading + parts.reduce(0) { $0 + 6 + $1 } + 10 + 2
    }
    /// The artwork's concentric inset when the leading visual is artwork, else the symbols' usual 3.5.
    private var leadingInset: CGFloat { activity.kind == .nowPlaying ? metrics.capsuleArtwork.leading : 3.5 }

    @ViewBuilder
    private var title: some View {
        if let title = activity.title {
            TickerText(text: title)
        }
    }

    @ViewBuilder
    private var subtitle: some View {
        if let subtitle = activity.subtitle {
            Text(subtitle).font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
        }
    }

    @ViewBuilder
    private var leading: some View {
        if activity.kind == .nowPlaying {
            CapsuleArtwork(image: model.media.artwork, tile: metrics.capsuleArtwork, height: height)
        } else {
            Image(systemName: activity.symbol ?? "sparkle")
                .font(.system(size: height * 0.5, weight: .semibold))
                .foregroundStyle(activity.tintHex.flatMap { Color(hex: $0) } ?? .white)
                .frame(width: height - 7, height: height - 7)
        }
    }
}
