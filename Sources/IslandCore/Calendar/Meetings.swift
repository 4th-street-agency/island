import Foundation

public struct MeetingLink: Equatable, Sendable {
    public enum Provider: String, Sendable {
        case zoom, meet, teams, webex, facetime
    }

    public var url: URL
    public var provider: Provider

    public init(url: URL, provider: Provider) {
        self.url = url
        self.provider = provider
    }

    public var name: String {
        switch provider {
        case .zoom: return "Zoom"
        case .meet: return "Meet"
        case .teams: return "Teams"
        case .webex: return "Webex"
        case .facetime: return "FaceTime"
        }
    }

    public var joinLabel: String { "Join \(name)" }
}

public enum MeetingLinkExtractor {
    private static let tail = #"[^\s<>"')\]]+"#
    private static let patterns: [(MeetingLink.Provider, String)] = [
        (.zoom, #"https://[\w.-]*zoom(gov)?\.us/(j|my|w|s)/"# + tail),
        (.meet, #"https://meet\.google\.com/[a-z]{3,4}-[a-z]{4}-[a-z]{3,4}"#),
        (.teams, #"https://teams\.(microsoft|live)\.com/(l/meetup-join|meet)/"# + tail),
        (.webex, #"https://[\w.-]+\.webex\.com/"# + tail),
        (.facetime, #"https://facetime\.apple\.com/join"# + tail),
    ]

    /// Searches the event URL, location and notes in that order.
    public static func firstLink(in texts: [String?]) -> MeetingLink? {
        for text in texts.compactMap({ $0 }) {
            for (provider, pattern) in patterns {
                if let range = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]),
                   let url = URL(string: String(text[range])) {
                    return MeetingLink(url: url, provider: provider)
                }
            }
        }
        return nil
    }
}

public struct CalendarItem: Identifiable, Equatable, Sendable {
    public var id: String
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var colorHex: String?
    public var meetingLink: MeetingLink?
    public var location: String?
    /// The user declined it: never a call for the break pause.
    public var declined: Bool
    /// Someone besides the user is invited: a meeting, not a block of the user's own time.
    public var hasOtherAttendees: Bool
    /// The user accepted it, or organized it.
    public var accepted: Bool

    public init(id: String, title: String, start: Date, end: Date, isAllDay: Bool,
                colorHex: String?, meetingLink: MeetingLink?, location: String?, declined: Bool = false,
                hasOtherAttendees: Bool = false, accepted: Bool = false) {
        self.declined = declined
        self.hasOtherAttendees = hasOtherAttendees
        self.accepted = accepted
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.colorHex = colorHex
        self.meetingLink = meetingLink
        self.location = location
    }
}

public enum EventPicker {
    /// Timed events that have not ended and start within the horizon, soonest first.
    public static func upcoming(_ items: [CalendarItem], now: Date, horizon: TimeInterval = 24 * 3600) -> [CalendarItem] {
        items
            .filter { !$0.isAllDay && $0.end > now && $0.start < now.addingTimeInterval(horizon) }
            .sorted { $0.start < $1.start }
    }

    /// Timed events that have not started yet and start within the horizon, soonest first. A meeting already in
    /// progress is skipped, so "up next" always means the next one.
    public static func next(_ items: [CalendarItem], now: Date, horizon: TimeInterval = 24 * 3600) -> [CalendarItem] {
        upcoming(items, now: now, horizon: horizon).filter { $0.start > now }
    }

    /// The Calendar tab's rows: meetings in progress first (so they can still be joined), the ones with a meeting
    /// link before those without (Isaac 2026-10-01), then by start time; then the ones to come, soonest first, at
    /// most `limit`. Up next uses `next` instead and skips the meeting in progress.
    public static func calendarTab(_ items: [CalendarItem], now: Date, limit: Int) -> [CalendarItem] {
        let rows = upcoming(items, now: now)
        // `upcoming` is in start order, and a stable partition keeps that order inside each group.
        let inProgress = rows.filter { $0.start <= now }
        let joinable = inProgress.filter { $0.meetingLink != nil }
        let other = inProgress.filter { $0.meetingLink == nil }
        return Array((joinable + other + rows.filter { $0.start > now }).prefix(limit))
    }

    /// A meeting longer than this is not a call for the break pause (a day blocked with a link in it).
    public static let longestCall: TimeInterval = 4 * 3600

    /// Whether an event is a call, whenever it happens: a join link, not all day, not declined, someone else in it that
    /// the user accepted or organized, and at most 4 hours long (stress test 2026-10-30: a focus block with a link held
    /// breaks off). The break pause and the rail's call ring both use it (final review of feat/rail-rings, 2026-11-16).
    public static func isCall(_ item: CalendarItem) -> Bool {
        item.meetingLink != nil && !item.isAllDay && !item.declined && item.hasOtherAttendees && item.accepted
            && item.end.timeIntervalSince(item.start) <= longestCall
    }

    /// A call (`isCall`) in progress, for the break pause (Isaac 2026-10-02: a muted call in a browser never touches
    /// the microphone).
    public static func callInProgress(_ items: [CalendarItem], now: Date) -> CalendarItem? {
        items.first { isCall($0) && $0.start <= now && now < $0.end }
    }

    /// How much of a meeting in progress has passed, 0 to 1; nil before it starts or once it has ended.
    public static func elapsed(_ item: CalendarItem, now: Date) -> Double? {
        let length = item.end.timeIntervalSince(item.start)
        guard length > 0, item.start <= now, now < item.end else { return nil }
        return now.timeIntervalSince(item.start) / length
    }

    /// The event to count down to: starts within `lead`, and stays until five minutes after it began. One that has
    /// not started yet goes ahead of one already under way (stress test 2026-10-30).
    public static func countdownTarget(_ items: [CalendarItem], now: Date, lead: TimeInterval) -> CalendarItem? {
        let targets = upcoming(items, now: now).filter { item in
            item.start.timeIntervalSince(now) <= lead && now.timeIntervalSince(item.start) < 5 * 60
        }
        return targets.first { $0.start > now } ?? targets.first
    }
}

public enum CountdownText {
    public static func until(_ start: Date, now: Date) -> String {
        let seconds = start.timeIntervalSince(now)
        if seconds <= 0 { return "now" }
        if seconds < 60 { return "in \(Int(seconds.rounded(.up)))s" }
        let minutes = Int((seconds / 60).rounded(.up))
        if minutes < 60 { return "in \(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "in \(hours) hr" : "in \(hours) hr \(rest) min"
    }
}

/// Which calendars Island reads. Calendars are turned off one by one, so a calendar added later is shown until it is hidden.
public enum CalendarFilter {
    public static func decode(_ stored: String) -> Set<String> {
        Set(stored.split(separator: "\n").map(String.init).filter { !$0.isEmpty })
    }

    /// Sorted so the stored value is stable.
    public static func encode(_ hidden: Set<String>) -> String {
        hidden.sorted().joined(separator: "\n")
    }

    public static func visible(_ all: [String], hidden: Set<String>) -> [String] {
        all.filter { !hidden.contains($0) }
    }

    public static func setting(_ id: String, shown: Bool, in hidden: Set<String>) -> Set<String> {
        var next = hidden
        if shown { next.remove(id) } else { next.insert(id) }
        return next
    }
}
