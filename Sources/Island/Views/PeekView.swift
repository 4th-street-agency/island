import SwiftUI
import IslandCore

/// Two lines for a moment: icon, title, subtitle. Later tasks add kind-specific leading visuals.
struct PeekView: View {
    let activity: LiveActivity
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            leading
            VStack(alignment: .leading, spacing: 1) {
                if let title = activity.title {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                }
                if let subtitle = activity.subtitle {
                    Text(subtitle).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .frame(maxHeight: .infinity)
    }

    @ViewBuilder
    private var leading: some View {
        if activity.kind == .nowPlaying {
            ArtworkView(image: model.media.artwork, size: 30, corner: 7)
        } else {
            let tint = activity.tintHex.flatMap { Color(hex: $0) } ?? .white
            ZStack {
                Circle().fill(tint.opacity(0.18))
                Image(systemName: activity.symbol ?? "sparkle")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
            }
            .frame(width: 28, height: 28)
        }
    }
}
