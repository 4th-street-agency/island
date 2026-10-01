import Foundation

/// Holds every live activity and decides which one the island shows.
public struct ActivityArbiter: Sendable {
    public private(set) var activities: [String: LiveActivity] = [:]

    public init() {}

    public mutating func apply(_ update: ActivityUpdate) {
        switch update {
        case .upsert(let activity): activities[activity.id] = activity
        case .remove(let id): activities[id] = nil
        }
    }

    /// Drops expired activities. Returns true when something was removed.
    @discardableResult
    public mutating func prune(now: Date) -> Bool {
        let before = activities.count
        activities = activities.filter { !$0.value.isExpired(at: now) }
        return activities.count != before
    }

    /// Highest priority wins; ties go to the most recently started.
    public func primary(now: Date) -> LiveActivity? {
        activities.values
            .filter { !$0.isExpired(at: now) }
            .max(by: Self.ranksBelow)
    }

    /// The island's child circle (spec 4.4): the ongoing activity ranked right after the top ongoing one, of a
    /// different kind. The top ongoing activity is the primary unless something transient covers it, and then the
    /// child stays what it was rather than swapping to the covered one. At most one; nil when there is no second.
    public func child(now: Date) -> LiveActivity? {
        let ongoing = activities.values
            .filter { $0.isOngoing && !$0.isExpired(at: now) }
            .sorted { Self.ranksBelow($1, $0) }
        guard let top = ongoing.first else { return nil }
        return ongoing.dropFirst().first { $0.kind != top.kind }
    }

    private static func ranksBelow(_ a: LiveActivity, _ b: LiveActivity) -> Bool {
        (a.priority, a.startedAt) < (b.priority, b.startedAt)
    }
}
