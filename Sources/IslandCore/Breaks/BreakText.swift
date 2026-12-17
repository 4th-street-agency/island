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

    /// The break live activity's value in the island (round 7): whole minutes to the next break, rounded up ("12m"),
    /// then seconds in the last minute ("45s").
    public static func liveCountdown(_ seconds: TimeInterval) -> String {
        let secs = max(0, Int(seconds.rounded(.up)))
        return secs >= 60 ? "\(Int((Double(secs) / 60).rounded(.up)))m" : "\(secs)s"
    }

    /// The live countdown as the child circle draws it: the digits large and the unit after them small ("12" "m").
    public struct ChildValue: Equatable, Sendable {
        public var number: String
        public var unit: String

        public init(number: String, unit: String) {
            self.number = number
            self.unit = unit
        }
    }

    /// Splits "12m" into its digits and its trailing unit.
    public static func childValue(_ text: String) -> ChildValue {
        let number = String(text.prefix { $0.isNumber })
        return ChildValue(number: number, unit: String(text.dropFirst(number.count)))
    }

    /// What the break live activity's child circle shows as text: its countdown, or nil for the pause sign while
    /// idle or smart paused ("Paused · full screen" has no number to draw, Isaac 2026-11-03).
    public static func childValue(of activity: LiveActivity) -> ChildValue? {
        guard activity.kind == .screenBreak, activity.symbol != IslandSymbols.breaksPaused,
              let text = activity.subtitle else { return nil }
        let value = childValue(text)
        return value.number.isEmpty ? nil : value
    }

    /// The live activity turns amber once it shows seconds.
    public static func liveCountdownIsUrgent(_ seconds: TimeInterval) -> Bool {
        Int(max(0, seconds).rounded(.up)) < 60
    }

    /// The break screen's clock: the locale's short time ("10:42 AM", "15:05").
    public static func clock(_ date: Date, locale: Locale = .autoupdatingCurrent,
                             timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var style = Date.FormatStyle(date: .omitted, time: .shortened, locale: locale)
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// The line under the clock: "Thursday, October 1".
    public static func clockDate(_ date: Date, locale: Locale = .autoupdatingCurrent,
                                 timeZone: TimeZone = .autoupdatingCurrent) -> String {
        var style = Date.FormatStyle(locale: locale).weekday(.wide).month(.wide).day()
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// The break live activity while a call, a full screen app or a screen recording holds the count (stress test
    /// 2026-10-30): "Paused · Zoom" (the app on the call, when known), "Paused · call", "Paused · full screen",
    /// "Paused · recording". nil in any other phase.
    public static func livePaused(_ phase: BreakPhase, app: String?) -> String? {
        switch phase {
        case .paused(.meeting): return "Paused · \(app ?? "call")"
        case .paused(.fullScreen): return "Paused · full screen"
        case .paused(.recording): return "Paused · recording"
        default: return nil
        }
    }

    /// The line above the big countdown: "Break starts in", or why the count is stopped. `callApp` names the app on
    /// a call, when known ("Paused: Zoom call").
    public static func title(for phase: BreakPhase, now: Date, calendar: Calendar = .autoupdatingCurrent,
                             callApp: String? = nil) -> String {
        switch phase {
        case .focusing, .countdown: return "Break starts in"
        case .waitingForTyping: return "Break is due"
        case .onBreak: return "On a break"
        case .paused(.meeting): return callApp.map { "Paused: \($0) call" } ?? "Paused: in a meeting"
        case .paused(.fullScreen): return "Paused: full screen app"
        case .paused(.recording): return "Paused: recording the screen"
        case .paused(.idle): return "Paused: idle"
        case .paused(.none): return "Paused"
        case .paused(.manual(let until)): return manualPause(until: until, now: now, calendar: calendar)
        }
    }

    private static func manualPause(until: Date, now: Date, calendar: Calendar) -> String {
        // Paused for the rest of the day (`BreakScheduler.morningAfter`).
        if until > now, until == BreakScheduler.morningAfter(now, calendar: calendar) {
            return "Paused until \(BreakScheduler.morningHour):00"
        }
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
