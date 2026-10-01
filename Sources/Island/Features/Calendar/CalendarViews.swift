import SwiftUI
import IslandCore

struct CalendarPage: View {
    @ObservedObject var calendar: CalendarFeature

    var body: some View {
        switch calendar.access {
        case .unknown:
            EmptyPanelState(symbol: "calendar", title: "See your next meeting",
                            detail: "Island reads your calendar and never changes it.",
                            action: ("Allow calendar access", { calendar.askForAccess() }))
        case .denied:
            EmptyPanelState(symbol: "calendar.badge.exclamationmark", title: "Calendar access is off",
                            detail: "Turn it on in System Settings, Privacy and Security, Calendars.",
                            action: ("Open System Settings", {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                            }))
        case .granted:
            TimelineView(.periodic(from: .now, by: 30)) { context in
                // Meetings in progress stay first, with Join; Up next on the glance card still skips them.
                let items = EventPicker.calendarTab(calendar.events, now: context.date, limit: 3)
                if items.isEmpty {
                    EmptyPanelState(symbol: "calendar", title: "No meetings in the next 24 hours",
                                    detail: "Enjoy the open time.",
                                    action: ("Open Calendar", { calendar.openCalendarApp() }))
                } else {
                    VStack(spacing: 6) {
                        ForEach(items) { item in
                            EventRow(item: item, now: context.date) { calendar.join(item) }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }
}

struct EventRow: View {
    let item: CalendarItem
    let now: Date
    let onJoin: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(accent)
                .frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(timeText)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                if let elapsed = EventPicker.elapsed(item, now: now) {
                    // How far the meeting in progress has run, in its calendar's colour.
                    Capsule().fill(.white.opacity(0.12))
                        .frame(height: 2)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in
                                Capsule().fill(accent).frame(width: max(2, proxy.size.width * elapsed), height: 2)
                            }
                        }
                        .frame(maxWidth: 160)
                        .padding(.top, 2)
                }
            }
            Spacer(minLength: 8)
            if let link = item.meetingLink {
                Button(link.joinLabel, action: onJoin).buttonStyle(IslandButtonStyle())
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
    }

    private var accent: Color { item.colorHex.flatMap { Color(hex: $0) } ?? .orange }

    /// A meeting in progress reads "Now, until 3:30 PM" in place of its start time.
    private var timeText: String {
        let start = item.start.formatted(date: .omitted, time: .shortened)
        let end = item.end.formatted(date: .omitted, time: .shortened)
        if item.start <= now { return "Now, until \(end)" }
        let day = Calendar.current.isDateInTomorrow(item.start) ? "Tomorrow, " : ""
        let soon = item.start.timeIntervalSince(now) < 2 * 3600 ? " · \(CountdownText.until(item.start, now: now))" : ""
        return "\(day)\(start) to \(end)\(soon)"
    }
}
