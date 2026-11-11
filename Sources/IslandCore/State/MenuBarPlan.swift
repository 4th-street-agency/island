import Foundation

/// How the menu bar activity items change from one refresh to the next, by the smallest step (Isaac 2026-11-11, fix
/// round 1): an item that stays is never torn down, so a click on it or VoiceOver focus on it survives a peek leaving
/// or an activity ending. Ids are in menu bar order, left to right, most urgent rightmost (final review 2026-11-11):
/// a new urgent item lands on the right, which is a rebuild, while a lower ranked ongoing one lands on the left.
public enum MenuBarPlan: Equatable, Sendable {
    /// The same ids in the same order: only the content changes.
    case update
    /// The new ids are the old ones with these gone; the rest keep their places.
    case remove([String])
    /// The new ids are the old ones with these in front, left to right. A new status item lands left of the ones
    /// already there, so they are created right to left.
    case prepend([String])
    /// Anything else (an insert in the middle, a reorder, a removal with a prepend): every item is made again.
    case rebuild

    public static func make(old: [String], new: [String]) -> MenuBarPlan {
        if old == new { return .update }
        if new.count < old.count, isSubsequence(new, of: old) {
            let kept = Set(new)
            return .remove(old.filter { !kept.contains($0) })
        }
        if new.count > old.count, Array(new.suffix(old.count)) == old {
            return .prepend(Array(new.prefix(new.count - old.count)))
        }
        return .rebuild
    }

    private static func isSubsequence(_ short: [String], of long: [String]) -> Bool {
        var rest = long[...]
        for id in short {
            guard let at = rest.firstIndex(of: id) else { return false }
            rest = rest[rest.index(after: at)...]
        }
        return true
    }
}
