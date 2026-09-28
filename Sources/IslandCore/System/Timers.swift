import Foundation

public struct CountdownTimer: Equatable, Sendable {
    public var startedAt: Date
    public var duration: TimeInterval

    public init(startedAt: Date, duration: TimeInterval) {
        self.startedAt = startedAt
        self.duration = duration
    }

    public var endsAt: Date { startedAt.addingTimeInterval(duration) }

    public func remaining(at now: Date) -> TimeInterval {
        max(0, endsAt.timeIntervalSince(now))
    }

    public func progress(at now: Date) -> Double {
        guard duration > 0 else { return 1 }
        return min(1, max(0, 1 - remaining(at: now) / duration))
    }

    public func isFinished(at now: Date) -> Bool {
        remaining(at: now) <= 0
    }
}

public enum KeepAwakeDuration: CaseIterable, Equatable, Sendable {
    case fifteenMinutes, oneHour, twoHours, untilStopped

    public var seconds: TimeInterval? {
        switch self {
        case .fifteenMinutes: return 900
        case .oneHour: return 3600
        case .twoHours: return 7200
        case .untilStopped: return nil
        }
    }

    public var title: String {
        switch self {
        case .fifteenMinutes: return "15 minutes"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .untilStopped: return "Until I stop it"
        }
    }
}
