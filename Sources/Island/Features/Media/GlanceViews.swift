import SwiftUI
import IslandCore

/// The right-hand card of the Now Playing tab: keep awake, the next meeting, CPU and memory.
struct GlanceCard: View {
    static let widestLabel = "Keep Awake"

    @ObservedObject var utilities: UtilitiesFeature
    @ObservedObject var calendar: CalendarFeature
    @ObservedObject var stats: SystemStatsSampler

    var body: some View {
        VStack(spacing: 0) {
            KeepAwakeRow(utilities: utilities)
            Hairline()
            UpNextRow(calendar: calendar)
            Hairline()
            GlanceRow(symbol: "cpu", label: "CPU") {
                MeterValue(fraction: stats.reading.cpuPercent / 100, text: cpuText, widest: widestValue)
            }
            Hairline()
            GlanceRow(symbol: "memorychip", label: "Memory") {
                MeterValue(fraction: stats.reading.memoryFraction, text: memoryText, widest: widestValue)
            }
        }
        .padding(.horizontal, 12)
    }

    private var cpuText: String { "\(Int(stats.reading.cpuPercent.rounded()))%" }
    private var memoryText: String { MemoryUsage.gigabytes(stats.reading.memoryUsed) }
    /// Both values are sized to the longer of the two, so the bars end at the same x whatever the memory size.
    private var widestValue: String { memoryText.count >= cpuText.count ? memoryText : cpuText }
}

struct Hairline: View {
    var body: some View {
        Rectangle().fill(.white.opacity(0.08)).frame(height: 1)
    }
}

/// One row: a 26 pt circular icon well, a 13 pt semibold label, then whatever trails.
struct GlanceRow<Trailing: View>: View {
    let symbol: String
    var tint: Color = .white.opacity(0.7)
    let label: String
    @ViewBuilder let trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(Circle().fill(tint.opacity(0.16)))
            // Sized to the widest label in the card (measured in the same font), so the four rows share one
            // label column and their bars line up, without a fixed point width that a font change could clip.
            ZStack(alignment: .leading) {
                Text(GlanceCard.widestLabel).hidden()
                Text(label)
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
            trailing().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(maxHeight: .infinity)
    }
}

struct KeepAwakeRow: View {
    @ObservedObject var utilities: UtilitiesFeature

    var body: some View {
        GlanceRow(symbol: IslandSymbols.keepAwake(on: utilities.keepAwakeOn), tint: utilities.keepAwakeOn ? (Color(hex: "#FFD60A") ?? .yellow) : .white.opacity(0.7),
                  label: "Keep Awake") {
            HStack(spacing: 8) {
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    Text(GlanceText.keepAwake(on: utilities.keepAwakeOn, until: utilities.keepAwakeUntil, now: context.date))
                        .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Toggle("Keep awake", isOn: Binding(
                    get: { utilities.keepAwakeOn },
                    set: { $0 ? utilities.keepAwake(.untilStopped) : utilities.stopKeepAwake() }))
                    .labelsHidden()
                    .toggleStyle(IslandSwitchStyle())
            }
        }
    }
}

struct UpNextRow: View {
    @ObservedObject var calendar: CalendarFeature

    var body: some View {
        GlanceRow(symbol: "calendar", tint: Color(hex: "#64D2FF") ?? .cyan, label: "Up next") {
            switch calendar.access {
            case .unknown:
                Button("Allow") { calendar.requestAccess() }.buttonStyle(IslandButtonStyle())
            case .denied:
                HStack(spacing: 8) {
                    Text("Calendar is off").font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    ArrowButton(help: "Open privacy settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    }
                }
            case .granted:
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    if let next = Self.nextToday(calendar.events, now: context.date) {
                        HStack(spacing: 8) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(next.title)
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                Text(GlanceText.upNext(start: next.start, now: context.date))
                                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                            }
                            if let link = next.meetingLink {
                                Button("Join") { calendar.join(next) }
                                    .buttonStyle(IslandButtonStyle())
                                    .help(link.joinLabel)
                            } else {
                                ArrowButton(help: "Open Calendar") { calendar.openCalendarApp() }
                            }
                        }
                    } else {
                        Text("Nothing else today")
                            .font(.system(size: 12)).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                    }
                }
            }
        }
    }

    /// The soonest timed event that has not started yet and starts today.
    static func nextToday(_ events: [CalendarItem], now: Date) -> CalendarItem? {
        EventPicker.next(events, now: now).first { Calendar.current.isDateInToday($0.start) }
    }
}

private struct ArrowButton: View {
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "arrow.up.right")
                .font(.system(size: 10, weight: .bold)).foregroundStyle(.white.opacity(0.85))
                .frame(width: 24, height: 24)
                .background(Circle().fill(.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(PressScaleStyle())
        .help(help)
    }
}

/// A thin bar with its value to the right, both right-aligned so CPU and memory line up.
private struct MeterValue: View {
    let fraction: Double
    let text: String
    let widest: String

    var body: some View {
        HStack(spacing: 10) {
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.15))
                    Capsule().fill(.white.opacity(0.9)).frame(width: geometry.size.width * min(1, max(0, fraction)))
                }
            }
            .frame(height: 4)
            ZStack(alignment: .trailing) {
                Text(widest).hidden()
                Text(text)
            }
            .font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            .lineLimit(1)
            .fixedSize()
        }
    }
}

/// A switch drawn in SwiftUI. The system `.switch` style is an embedded AppKit control that re-snaps to whole
/// pixels after the panel's open spring settles, so it jumped on its own; this one moves with the panel.
struct IslandSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(IslandMotion.hoverIn.animation) { configuration.isOn.toggle() }
        } label: {
            Capsule()
                .fill(configuration.isOn ? Color.islandGreen : .white.opacity(0.18))
                .frame(width: 32, height: 19)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).frame(width: 15, height: 15).padding(2)
                        .shadow(color: .black.opacity(0.25), radius: 1, y: 0.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}
