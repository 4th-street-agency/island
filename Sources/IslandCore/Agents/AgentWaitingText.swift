import Foundation

/// The words on the compact "needs you" pill: the session's name when one waits, a count when several do.
public enum AgentWaitingText {
    /// The most characters the pill text may have.
    public static let maxLength = 24

    public static func pill(for waiting: [AgentSession]) -> String {
        switch waiting.count {
        case 0: return "Needs you"
        case 1:
            let suffix = " needs you"
            let room = maxLength - suffix.count
            let title = waiting[0].title
            guard title.count > room else { return title + suffix }
            return String(title.prefix(room - 1)).trimmingCharacters(in: .whitespaces) + "…" + suffix
        default: return "\(waiting.count) need you"
        }
    }
}
