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
            .max { ($0.priority, $0.startedAt) < ($1.priority, $1.startedAt) }
    }
}
