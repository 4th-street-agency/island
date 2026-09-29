import SwiftUI
import IslandCore

/// Battery glyph and percent in the panel header, with a bolt while charging. Reads PowerFeature's snapshot,
/// refreshed every 30 s while the panel is on screen; renders nothing on a Mac without a battery.
struct HeaderBattery: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            let snapshot = PowerFeature.snapshot()
            if snapshot.hasBattery, let percent = snapshot.percent {
                HStack(spacing: 4) {
                    if snapshot.charging {
                        Image(systemName: "bolt.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(Color.islandGreen)
                    }
                    Text("\(percent)%")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.75))
                    BatteryGlyph(fraction: Double(percent) / 100, tint: tint(percent: percent, snapshot: snapshot))
                }
                .padding(.horizontal, 6)
                .help(snapshot.charging ? "Charging, \(percent)%" : "Battery, \(percent)%")
            }
        }
    }

    private func tint(percent: Int, snapshot: PowerSnapshot) -> Color {
        if snapshot.charging { return .islandGreen }
        if percent <= 20 { return .red }
        return .white.opacity(0.85)
    }
}

private struct BatteryGlyph: View {
    let fraction: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(.white.opacity(0.2))
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .fill(tint)
                    .frame(width: max(3, 20 * min(1, max(0, fraction))), height: 8)
                    .padding(.leading, 2)
            }
            .frame(width: 24, height: 12)
            Capsule().fill(.white.opacity(0.3)).frame(width: 1.5, height: 5)
        }
    }
}
