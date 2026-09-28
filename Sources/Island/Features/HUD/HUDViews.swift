import SwiftUI
import IslandCore

struct HUDCompactView: View {
    let activity: LiveActivity
    let height: CGFloat

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: activity.symbol ?? "speaker.wave.2.fill")
                .font(.system(size: height * 0.46, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: height - 4)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(.white).frame(width: max(0, geometry.size.width * (activity.progress ?? 0)))
                }
            }
            .frame(height: 5)
            Text(activity.subtitle ?? "")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 38, alignment: .trailing)
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .animation(IslandMotion.contentIn.animation, value: activity.progress)
    }
}
