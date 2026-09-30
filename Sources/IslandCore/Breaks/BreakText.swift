import Foundation

/// The words on the Breaks page (spec 5.1).
public enum BreakText {
    /// 45 -> "45 secs", 180 -> "3 mins", 90 -> "1 min 30 secs".
    public static func duration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let minutes = total / 60
        let secs = total % 60
        if minutes == 0 { return unit(secs, "sec") }
        return secs == 0 ? unit(minutes, "min") : "\(unit(minutes, "min")) \(unit(secs, "sec"))"
    }

    /// Focus time to the whole minute: "30 mins", "1 h 5 mins".
    public static func focus(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return unit(minutes, "min") }
        return rest == 0 ? "\(hours) h" : "\(hours) h \(unit(rest, "min"))"
    }

    /// "Short · 45 secs", "Long · 3 mins". Minutes plus seconds would not fit the Breaks page's row, so that
    /// reads "Short · 1:15".
    public static func upcoming(kind: BreakKind, duration seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        let length = total >= 60 && total % 60 != 0
            ? "\(total / 60):\(String(format: "%02d", total % 60))" : duration(seconds)
        return "\(kind == .long ? "Long" : "Short") · \(length)"
    }

    /// The line above the big countdown: "Break starts in", or why the count is stopped.
    public static func title(for phase: BreakPhase, now: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        switch phase {
        case .focusing, .countdown: return "Break starts in"
        case .waitingForTyping: return "Break is due"
        case .onBreak: return "On a break"
        case .paused(.meeting): return "Paused: in a meeting"
        case .paused(.fullScreen): return "Paused: full screen app"
        case .paused(.none): return "Paused"
        case .paused(.manual(let until)): return manualPause(until: until, now: now, calendar: calendar)
        }
    }

    private static func manualPause(until: Date, now: Date, calendar: Calendar) -> String {
        if until > now, calendar.startOfDay(for: until) == until { return "Paused until tomorrow" }
        let minutes = max(1, Int((until.timeIntervalSince(now) / 60).rounded(.up)))
        let hours = minutes / 60
        let rest = minutes % 60
        if hours == 0 { return "Paused for \(minutes) min" }
        return rest == 0 ? "Paused for \(hours) h" : "Paused for \(hours) h \(rest) min"
    }

    private static func unit(_ count: Int, _ name: String) -> String {
        "\(count) \(name)\(count == 1 ? "" : "s")"
    }
}
