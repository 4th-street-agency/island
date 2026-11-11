import Foundation

/// Holds every live activity and decides which one the island shows.
public struct ActivityArbiter: Sendable {
    public private(set) var activities: [String: LiveActivity] = [:]
    /// When each notice (`LiveActivity.isNotice`) first became the primary. Its time on screen counts from then.
    private var firstShown: [String: Date] = [:]

    /// Notices show over every ongoing activity (the meeting countdown, at 80, is the highest) but below the pre-break
    /// countdown (85), an agent waiting, the HUD and capture (Isaac 2026-10-30). A notice that asks for more keeps it.
    public static let noticePriority = 82
    /// A notice that has not been shown this long after it started is dropped unseen.
    public static let noticeMaxWait: TimeInterval = 60

    public init() {}

    public mutating func apply(_ update: ActivityUpdate) {
        switch update {
        case .upsert(let activity):
            // The same notice posted again (a new track, a new alert) is a new notice: its clock starts over.
            if let old = activities[activity.id], old.startedAt != activity.startedAt || old.expiresAt != activity.expiresAt {
                firstShown[activity.id] = nil
            }
            activities[activity.id] = activity
        case .remove(let id):
            activities[id] = nil
            firstShown[id] = nil
        }
    }

    /// Drops expired activities. Returns true when something was removed.
    @discardableResult
    public mutating func prune(now: Date) -> Bool {
        let before = activities.count
        activities = activities.filter { isLive($0.value, at: now) }
        firstShown = firstShown.filter { activities[$0.key] != nil }
        return activities.count != before
    }

    /// Highest rank wins; ties go to the most recently started. Asking is showing: a notice that wins here for the
    /// first time starts its time on screen now, so one that waited behind something higher still gets all of it.
    /// In notch style an activity that prefers the side circle never wins: with nothing else live the island stays
    /// the bare notch and that activity is the child beside it.
    public mutating func primary(now: Date, notchStyle: Bool = false) -> LiveActivity? {
        let winner = winner(now: now, notchStyle: notchStyle)
        if let winner, winner.isNotice, firstShown[winner.id] == nil { firstShown[winner.id] = now }
        return winner
    }

    /// The primary as an island of another style would draw it (all displays, 2026-11-02), without starting a
    /// notice's time on screen: `primary(now:notchStyle:)` is asked once per refresh, for the active display.
    public func candidate(now: Date, notchStyle: Bool) -> LiveActivity? {
        winner(now: now, notchStyle: notchStyle)
    }

    /// The island's child circle (spec 4.4): the ongoing activity ranked right after the top ongoing one, of a
    /// different kind. The top ongoing activity is the primary unless something transient covers it, and then the
    /// child stays what it was rather than swapping to the covered one. A primary that is neither ongoing nor timed (an
    /// agent waiting, a recording, the pre-break countdown) holds the island until something changes, so it covers no
    /// ongoing activity: the child is then the top ongoing one, or the meeting would never be drawn (stress test
    /// 2026-10-30). In notch style the top ongoing one is the first that may take the pill (`preferSideCircle`), and
    /// with none the side circle activity is the child on its own. At most one; nil when there is no second.
    public func child(now: Date, notchStyle: Bool = false) -> LiveActivity? {
        let ongoing = activities.values
            .filter { $0.isOngoing && isLive($0, at: now) }
            .sorted { Self.ranksBelow($1, $0) }
        guard let first = ongoing.first else { return nil }
        if let primary = winner(now: now, notchStyle: notchStyle), !primary.isOngoing, primary.expiresAt == nil {
            return first
        }
        guard let top = ongoing.first(where: { !Self.staysBeside($0, notchStyle: notchStyle) }) else { return first }
        return ongoing.first { $0.id != top.id && $0.kind != top.kind }
    }

    /// Every live activity, highest rank first, by the rule `winner` uses (ties to the most recently started). It starts
    /// no notice's clock, so the menu bar items asking for their chips never cost a notice its time on screen (Edge
    /// Rail step 3, menu bar since Isaac 2026-11-11). A notice still waiting for its turn is listed; `primary` is what
    /// starts it.
    public func ranked(now: Date) -> [LiveActivity] {
        activities.values
            .filter { isLive($0, at: now) }
            .sorted { Self.ranksBelow($1, $0) }
    }

    private func winner(now: Date, notchStyle: Bool) -> LiveActivity? {
        activities.values
            .filter { isLive($0, at: now) && !Self.staysBeside($0, notchStyle: notchStyle) }
            .max(by: Self.ranksBelow)
    }

    private static func staysBeside(_ activity: LiveActivity, notchStyle: Bool) -> Bool {
        notchStyle && activity.preferSideCircle
    }

    /// A notice is live for its own length from when it was first shown, and waits unseen up to `noticeMaxWait`.
    /// Everything else lives until its `expiresAt`.
    private func isLive(_ activity: LiveActivity, at now: Date) -> Bool {
        guard activity.isNotice, let expiresAt = activity.expiresAt else { return !activity.isExpired(at: now) }
        guard let shown = firstShown[activity.id] else { return now < activity.startedAt + Self.noticeMaxWait }
        return now < shown + max(0, expiresAt.timeIntervalSince(activity.startedAt))
    }

    private static func rank(_ activity: LiveActivity) -> Int {
        activity.isNotice ? max(activity.priority, noticePriority) : activity.priority
    }

    private static func ranksBelow(_ a: LiveActivity, _ b: LiveActivity) -> Bool {
        (rank(a), a.startedAt) < (rank(b), b.startedAt)
    }
}
