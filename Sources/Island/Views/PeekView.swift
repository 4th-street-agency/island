import SwiftUI
import IslandCore

/// A notification for a moment, as a one-line extended pill at capsule height (Isaac 2026-10-01: drop-downs reached
/// too far down). Floating: tinted symbol, title, then the subtitle in 60% white, the subtitle truncating before the
/// title. Notch style: symbol and title in the left ear, subtitle in the right ear (`NotchEars`).
struct PeekView: View {
    let activity: LiveActivity
    @ObservedObject var model: AppModel
    @Environment(\.islandNotch) private var notch

    var body: some View {
        Group {
            if notch == nil {
                HStack(spacing: 6) {
                    leading
                    title.layoutPriority(1)
                    subtitle
                    Spacer(minLength: 0)
                }
                .padding(.leading, leadingInset)
                .padding(.trailing, 10)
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

    private var height: CGFloat { model.metrics.capsuleHeight }
    /// The artwork's concentric inset when the leading visual is artwork, else the symbols' usual 3.5.
    private var leadingInset: CGFloat { activity.kind == .nowPlaying ? model.metrics.capsuleArtwork.leading : 3.5 }

    @ViewBuilder
    private var title: some View {
        if let title = activity.title {
            Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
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
            CapsuleArtwork(image: model.media.artwork, tile: model.metrics.capsuleArtwork, height: height)
        } else {
            Image(systemName: activity.symbol ?? "sparkle")
                .font(.system(size: height * 0.5, weight: .semibold))
                .foregroundStyle(activity.tintHex.flatMap { Color(hex: $0) } ?? .white)
                .frame(width: height - 7, height: height - 7)
        }
    }
}
