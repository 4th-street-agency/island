import SwiftUI
import IslandCore

struct HUDCompactView: View {
    let activity: LiveActivity
    let height: CGFloat

    var body: some View {
        // In notch style the symbol and level bar take the left ear (the bar fills what is left of it) and the
        // percent the right ear, so nothing sits behind the notch.
        NotchEars(spacing: 8, leftFills: true, leading: 10, trailing: 10) {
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
            }
        } right: {
            Text(activity.subtitle ?? "")
                .font(.system(size: 11, weight: .semibold).monospacedDigit())
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 38, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
        .animation(IslandMotion.contentIn.animation, value: activity.progress)
    }
}
