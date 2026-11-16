import Foundation

/// One progress ring on the slim edge rail (rail rings design, 2026-11-13): Now Playing, the next call and the next
/// break. Pure values: the ring table gives each kind its tool, symbol and color, and the settled readings in the
/// plan's global constraints give the call event, "done for the day", the value formats and the held layout.
/// A fuller ring always means sooner (or further along, for music).
public struct EdgeRailRing: Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case music, call, breaks

        public var tool: EdgeRailTool {
            switch self {
            case .music: .media
            case .call: .calendar
            case .breaks: .breaks
            }
        }

        public var symbol: String {
            switch self {
            case .music: "music.note"
            case .call: "video.fill"
            case .breaks: IslandSymbols.screenBreak
            }
        }

        public var colorHex: String {
            switch self {
            case .music: "#FF375F"
            case .call: "#30D158"
            case .breaks: "#FFD60A"
            }
        }
    }

    public var kind: Kind
    /// Finite, 0...1.
    public var progress: Double
    /// At most 5 characters.
    public var value: String
    /// The ring's accessibility label.
    public var spoken: String

    public init(kind: Kind, progress: Double, value: String, spoken: String) {
        self.kind = kind
        self.progress = progress
        self.value = value
        self.spoken = spoken
    }

    /// The call ring starts filling this long before the call.
    public static let callLead: TimeInterval = 3600
    /// The value of a track with no length (a live stream).
    public static let liveValue = "-"

    private static let hourCap = 99

    // MARK: Values

    /// Under an hour `Nm` (minutes rounded up), from 60 minutes whole hours `Nh` capped at `99h`; zero or less,
    /// and anything not a number, is `now`.
    public static func minutesText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds > 0 else { return "now" }
        let minutes = wholeMinutes(seconds)
        return minutes < 60 ? "\(minutes)m" : "\(min(minutes / 60, hourCap))h"
    }

    /// Under an hour `m:ss` (seconds rounded up), from an hour whole hours `Nh` capped at `99h`.
    public static func trackText(_ secondsLeft: TimeInterval) -> String {
        let seconds = secondsLeft.isFinite ? max(0, secondsLeft) : 0
        let whole = seconds >= 1e9 ? 1_000_000_000 : Int(seconds.rounded(.up))
        if whole >= 3600 { return "\(min(whole / 3600, hourCap))h" }
        return "\(whole / 60):" + (whole % 60 < 10 ? "0" : "") + "\(whole % 60)"
    }

    private static func wholeMinutes(_ seconds: TimeInterval) -> Int {
        Int((min(seconds, 1e9) / 60).rounded(.up))
    }

    private static func plural(_ count: Int, _ unit: String) -> String {
        "\(count) \(unit)" + (count == 1 ? "" : "s")
    }

    /// "12 minutes", "1 hour", matching `minutesText`.
    private static func spokenSpan(_ seconds: TimeInterval) -> String {
        let minutes = wholeMinutes(max(seconds, 0))
        return minutes < 60 ? plural(minutes, "minute") : plural(min(minutes / 60, hourCap), "hour")
    }

    // MARK: Rings

    /// Nil unless something is playing. A track with no usable length is full and `-`, spoken "live".
    public static func music(_ track: NowPlaying?, now: Date) -> EdgeRailRing? {
        guard let track, track.hasContent, track.isPlaying else { return nil }
        guard let duration = track.duration, duration.isFinite, duration > 0 else {
            return EdgeRailRing(kind: .music, progress: 1, value: liveValue, spoken: "Now Playing, live")
        }
        let raw = track.elapsed(at: now)
        let elapsed = raw.isFinite ? min(max(raw, 0), duration) : 0
        let left = duration - elapsed
        // Clamped as `trackText` is: a finite length past Int.max seconds would trap (final review of
        // feat/rail-rings, 2026-11-16).
        let whole = left.isFinite ? Int(min(left, 1e9).rounded(.up)) : 0
        let spoken = whole >= 3600 ? plural(min(whole / 3600, hourCap), "hour") : trackText(left)
        return EdgeRailRing(kind: .music, progress: elapsed / duration, value: trackText(left),
                            spoken: "Now Playing, \(spoken) left")
    }

    /// The call the ring counts to: the first of `EventPicker.upcoming` that is a call (`EventPicker.isCall`: a link,
    /// someone else in it, accepted, not declined, at most `longestCall`) and is either under way or starts today. A
    /// day blocked with a link in it no longer hides the real call after it (final review of feat/rail-rings,
    /// 2026-11-16).
    public static func nextCall(_ events: [CalendarItem], now: Date, calendar: Calendar) -> CalendarItem? {
        EventPicker.upcoming(events, now: now).first {
            EventPicker.isCall($0) && ($0.start <= now || calendar.isDate($0.start, inSameDayAs: now))
        }
    }

    /// Nil without a call. Under way it is full and `now`; before that it fills over the last hour.
    public static func call(_ events: [CalendarItem], now: Date, calendar: Calendar) -> EdgeRailRing? {
        guard let event = nextCall(events, now: now, calendar: calendar) else { return nil }
        let left = event.start.timeIntervalSince(now)
        if left <= 0 {
            return EdgeRailRing(kind: .call, progress: 1, value: "now", spoken: "Calendar, call now")
        }
        return EdgeRailRing(kind: .call, progress: 1 - min(left, callLead) / callLead, value: minutesText(left),
                            spoken: "Calendar, call in \(spokenSpan(left))")
    }

    /// Nil when breaks are off or done for the day (a manual pause to the next morning or later). Any shorter or
    /// smart pause keeps the ring where it stopped.
    public static func breaks(_ scheduler: BreakScheduler, enabled: Bool, now: Date, calendar: Calendar) -> EdgeRailRing? {
        guard enabled else { return nil }
        let breakNow = EdgeRailRing(kind: .breaks, progress: 1, value: "now", spoken: "Breaks, break now")
        switch scheduler.phase {
        case .paused(.manual(let until)) where until >= BreakScheduler.morningAfter(now, calendar: calendar):
            return nil
        case .countdown, .waitingForTyping, .onBreak:
            return breakNow
        case .focusing, .paused:
            let left = scheduler.focusUntilBreak
            guard left > 0 else { return breakNow }
            return EdgeRailRing(kind: .breaks, progress: min(1, max(0, scheduler.progressToBreak)),
                                value: minutesText(left), spoken: "Breaks, next break in \(spokenSpan(left))")
        }
    }

    /// The rings in use, in ring order (music, call, breaks).
    public static func current(track: NowPlaying?, events: [CalendarItem], breaks scheduler: BreakScheduler,
                               breaksEnabled: Bool, now: Date, calendar: Calendar) -> [EdgeRailRing] {
        [music(track, now: now), call(events, now: now, calendar: calendar),
         breaks(scheduler, enabled: breaksEnabled, now: now, calendar: calendar)].compactMap { $0 }
    }

    /// The rings drawn while the layout is held: `shown`'s kinds in `shown`'s order, each with its fresh value when
    /// it has one and its last value when it has gone out of use. Kinds only in `fresh` are not added.
    public static func held(_ shown: [EdgeRailRing], fresh: [EdgeRailRing]) -> [EdgeRailRing] {
        shown.map { ring in fresh.first { $0.kind == ring.kind } ?? ring }
    }


    /// Whether the ring rows are held: the rail is open, pressed or being placed, or it closed less than
    /// `EdgeRailMotion.closeSettled` ago (`closedAt` and `now` on one monotonic clock). Rows applied before the close
    /// settles would jump while the tools are still fading and the body has not shrunk (final review of
    /// feat/rail-rings, 2026-11-16: pausing a song from the Now Playing card did it).
    public static func holdsLayout(open: Bool, pressed: Bool, placing: Bool, closedAt: TimeInterval?,
                                   now: TimeInterval) -> Bool {
        if open || pressed || placing { return true }
        guard let closedAt else { return false }
        return now < closedAt + EdgeRailMotion.closeSettled
    }

    /// The rings to draw: `held` while the layout is held, the fresh set otherwise.
    public static func shown(current: [EdgeRailRing], fresh: [EdgeRailRing], holding: Bool) -> [EdgeRailRing] {
        holding ? held(current, fresh: fresh) : fresh
    }
}
