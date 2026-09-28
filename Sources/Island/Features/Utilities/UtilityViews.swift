import SwiftUI
import IslandCore

struct HeaderIcon: View {
    let symbol: String
    var active = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(active ? (Color(hex: "#FFD60A") ?? .yellow) : .white.opacity(0.6))
            .frame(width: 26, height: 22)
            .contentShape(Rectangle())
    }
}

struct UtilityControls: View {
    @ObservedObject var utilities: UtilitiesFeature

    var body: some View {
        HStack(spacing: 2) {
            Menu {
                if utilities.keepAwakeOn {
                    Button("Stop keeping awake") { utilities.stopKeepAwake() }
                } else {
                    ForEach(KeepAwakeDuration.allCases, id: \.self) { duration in
                        Button(duration.title) { utilities.keepAwake(duration) }
                    }
                }
            } label: {
                HeaderIcon(symbol: utilities.keepAwakeOn ? "cup.and.saucer.fill" : "cup.and.saucer", active: utilities.keepAwakeOn)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Keep this Mac awake")

            Menu {
                if utilities.timer != nil {
                    Button("Cancel timer") { utilities.cancelTimer() }
                    Divider()
                }
                ForEach([5, 15, 25], id: \.self) { minutes in
                    Button("\(minutes) minutes") { utilities.startTimer(minutes: minutes) }
                }
            } label: {
                HeaderIcon(symbol: "timer", active: utilities.timer != nil)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Timer")
        }
    }
}
