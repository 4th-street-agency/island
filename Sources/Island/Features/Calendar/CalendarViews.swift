import SwiftUI
import IslandCore

struct CalendarPage: View {
    @ObservedObject var calendar: CalendarFeature

    var body: some View {
        switch calendar.access {
        case .unknown:
            EmptyPanelState(symbol: "calendar", title: "See your next meeting",
                            detail: "Island reads your calendar and never changes it.",
                            action: ("Allow calendar access", { calendar.requestAccess() }))
        case .denied:
            EmptyPanelState(symbol: "calendar.badge.exclamationmark", title: "Calendar access is off",
                            detail: "Turn it on in System Settings, Privacy and Security, Calendars.",
                            action: ("Open System Settings", {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                            }))
        case .granted:
            TimelineView(.periodic(from: .now, by: 30)) { context in
                let items = Array(EventPicker.upcoming(calendar.events, now: context.date).prefix(3))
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
                .fill(item.colorHex.flatMap { Color(hex: $0) } ?? .orange)
                .frame(width: 4, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(timeText)
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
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

    private var timeText: String {
        let start = item.start.formatted(date: .omitted, time: .shortened)
        let end = item.end.formatted(date: .omitted, time: .shortened)
        if item.start <= now { return "Now, until \(end)" }
        let day = Calendar.current.isDateInTomorrow(item.start) ? "Tomorrow, " : ""
        let soon = item.start.timeIntervalSince(now) < 2 * 3600 ? " · \(CountdownText.until(item.start, now: now))" : ""
        return "\(day)\(start) to \(end)\(soon)"
    }
}
