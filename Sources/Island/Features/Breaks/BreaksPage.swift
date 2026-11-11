import SwiftUI
import IslandCore

/// The Breaks page (spec 5.1): two cards side by side in the Media page's layout. On the left the countdown to
/// the next break with its buttons, on the right three facts about today. Plain SwiftUI controls only, like the
/// rest of the panel.
struct BreaksPage: View {
    @ObservedObject var breaks: BreaksFeature
    /// The inline "Pause for" choice row replaces the pills while it is open.
    @State private var choosingPause: Bool

    init(breaks: BreaksFeature, choosingPause: Bool = false) {
        self.breaks = breaks
        _choosingPause = State(initialValue: choosingPause)
    }

    var body: some View {
        GeometryReader { proxy in
            // Ticks every second for the time left in a pause or a break; the scheduler's own changes arrive
            // through `breaks`. A fixed anchor, so a re-render does not restart the schedule.
            let countdown = TimelineView(.periodic(from: Date(timeIntervalSinceReferenceDate: 0), by: 1)) { context in
                BreakCountdownCard(breaks: breaks, now: context.date, choosingPause: $choosingPause)
            }
            if proxy.size.width < MediaPage.singleColumnBelow {
                // The edge rail's card is 300 wide: the countdown above the facts, as the Media page stacks (final
                // review 2026-11-10; side by side the facts ran out of their column and the title clipped).
                let usable = proxy.size.height - 10
                VStack(spacing: 10) {
                    countdown
                        .frame(width: proxy.size.width, height: usable * 0.5)
                        .modifier(CardBackground())
                    BreakFactsCard(breaks: breaks)
                        .frame(width: proxy.size.width, height: usable * 0.5)
                        .modifier(CardBackground())
                }
            } else {
                let usable = proxy.size.width - 10
                HStack(spacing: 10) {
                    countdown
                        .frame(width: usable * 0.52, height: proxy.size.height)
                        .modifier(CardBackground())
                    BreakFactsCard(breaks: breaks)
                        .frame(width: usable * 0.48, height: proxy.size.height)
                        .modifier(CardBackground())
                }
            }
        }
    }
}

private struct BreakCountdownCard: View {
    @ObservedObject var breaks: BreaksFeature
    let now: Date
    @Binding var choosingPause: Bool
    @Environment(\.narrowPage) private var narrow

    private var amber: Color { TimerPage.amber }
    private var scheduler: BreakScheduler { breaks.scheduler }
    private var enabled: Bool { breaks.isEnabled }
    private var onBreak: Bool { scheduler.isOnBreak }
    private var manuallyPaused: Bool { scheduler.manualPauseUntil != nil }
    private var isPaused: Bool {
        if case .paused = scheduler.phase { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            topRow
            Spacer(minLength: 0)
            Text(readout)
                .font(.system(size: 44, weight: .bold, design: .monospaced))
                .foregroundStyle(amber.opacity(enabled && !isPaused ? 1 : 0.5))
                .lineLimit(1).minimumScaleFactor(0.6)
            Spacer(minLength: 0)
            bottomRow
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        // A break starting, or breaks being turned off, closes the choices rather than leaving live buttons.
        .onChange(of: onBreak) { _, isOn in if isOn { choosingPause = false } }
        .onChange(of: enabled) { _, isOn in if !isOn { choosingPause = false } }
    }

    // MARK: Rows

    private var topRow: some View {
        // No HStack spacing and explicit padding instead: it would also apply around the Spacer and cost the
        // title 20 pt, which the longest pause titles ("Paused: full screen app") need.
        HStack(spacing: 0) {
            Image(systemName: IslandSymbols.screenBreak)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(amber)
                .frame(width: 28, height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(amber.opacity(0.2)))
            // A long title ("Paused: recording the screen", a call app's name) wraps at a word in the edge rail's
            // card rather than ending in an ellipsis mid word (stress test 2026-11-11); one line in the panel.
            Text(title)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                .lineLimit(narrow ? 2 : 1).minimumScaleFactor(0.8)
                .padding(.leading, 10)
            Spacer(minLength: 0)
            pausePill.padding(.leading, 8)
        }
        .frame(minHeight: 28)
    }

    @ViewBuilder private var pausePill: some View {
        if !enabled {
            Button("Turn on") { Prefs.set(true, .breaksEnabled) }
                .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 24, font: 12))
        } else if choosingPause {
            Button("Cancel") { choosingPause = false }
                .buttonStyle(grey(height: 24))
        } else if manuallyPaused {
            Button("Resume") { breaks.resume() }
                .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 24, font: 12))
        } else {
            Button("Pause") { choosingPause = true }
                .buttonStyle(grey(height: 24))
                .disabled(onBreak).opacity(onBreak ? 0.4 : 1)
        }
    }

    @ViewBuilder private var bottomRow: some View {
        if choosingPause {
            HStack(spacing: 6) {
                pauseChoice("30 min") { breaks.pause(for: 30 * 60) }
                pauseChoice("1 h") { breaks.pause(for: 60 * 60) }
                pauseChoice("Until tomorrow") { breaks.pauseUntilTomorrow() }
            }
            .frame(height: 28)
            .disabled(!enabled || onBreak)
        } else {
            // The edge rail's 300 wide card has no room for the panel's padding: "Start break" truncated there, so
            // the pills tighten rather than cut their labels (final review 2026-11-10).
            ViewThatFits(in: .horizontal) {
                actionRow(padding: 10)
                actionRow(padding: 6)
            }
            .frame(height: 28)
        }
    }

    private func actionRow(padding: CGFloat) -> some View {
        let idle = !enabled || onBreak
        // Only a due break uses a snooze; moving the next one while focusing is always allowed.
        let snooze = idle || !scheduler.canPostponeNow
        return HStack(spacing: 6) {
            Button("Start break") { breaks.startNow() }
                .buttonStyle(TimerPillStyle(fill: amber.opacity(0.28), foreground: amber, height: 28, font: 12, padding: padding))
                .disabled(idle).opacity(idle ? 0.4 : 1)
            ForEach([1, 5, 15], id: \.self) { minutes in
                Button("+\(minutes)m") { breaks.postpone(Double(minutes) * 60) }
                    .buttonStyle(grey(height: 28, padding: padding))
                    .disabled(snooze).opacity(snooze ? 0.4 : 1)
                    .help(!idle && snooze ? "No snoozes left today" : "")
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func pauseChoice(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(label) {
            action()
            choosingPause = false
        }
        .buttonStyle(grey(height: 28))
    }

    private func grey(height: CGFloat, padding: CGFloat? = nil) -> TimerPillStyle {
        TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: height, font: 12,
                       padding: padding ?? (height > 24 ? 10 : 12))
    }

    // MARK: Text

    private var title: String {
        enabled ? BreakText.title(for: scheduler.phase, now: now, callApp: breaks.callApp) : "Breaks are off"
    }

    private var readout: String {
        guard enabled else { return "Off" }
        if case .onBreak(_, let endsAt) = scheduler.phase {
            return ClockText.format(endsAt.timeIntervalSince(now).rounded(.up))
        }
        return ClockText.format(scheduler.focusUntilBreak.rounded(.up))
    }
}

/// Current focus time, the upcoming break and breaks skipped today, in the Glance card's row style.
private struct BreakFactsCard: View {
    @ObservedObject var breaks: BreaksFeature

    var body: some View {
        let scheduler = breaks.scheduler
        VStack(spacing: 0) {
            GlanceRow(symbol: IslandSymbols.focusTime, tint: Color(hex: "#FFD60A") ?? .yellow, label: "Current focus time") {
                value(BreakText.focus(scheduler.focusSeconds))
            }
            Hairline()
            GlanceRow(symbol: "leaf.fill", tint: Color(hex: "#BF5AF2") ?? .purple, label: "Upcoming break") {
                value(BreakText.upcoming(kind: scheduler.upcomingKind, duration: scheduler.upcomingDuration))
            }
            Hairline()
            GlanceRow(symbol: "chevron.forward.2", label: "Breaks skipped today") {
                value("\(scheduler.skippedToday)")
            }
        }
        .padding(.horizontal, 12)
    }

    private func value(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.8)
    }
}
