import Foundation

/// Whether a session that just stopped working earns a "done" notice.
public enum AgentDoneNotice {
    /// A session must have worked at least this long. Quick replies are not worth an interruption.
    public static let minimumWork: TimeInterval = 60

    public static func shouldNotify(enabled: Bool, workStartedAt: Date?, finishedAt: Date) -> Bool {
        guard enabled, let workStartedAt else { return false }
        return finishedAt.timeIntervalSince(workStartedAt) >= minimumWork
    }
}
