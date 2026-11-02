import Foundation

/// One card in the tray: an item on its own, or a stack of screenshots (spec "Stacks").
public enum TrayEntry: Equatable, Identifiable, Sendable {
    case single(TrayItem)
    /// Two or more screenshots, newest first.
    case stack([TrayItem])

    public var items: [TrayItem] {
        switch self {
        case .single(let item): return [item]
        case .stack(let items): return items
        }
    }

    /// The newest item's id.
    public var id: UUID { items[0].id }
    public var ids: [UUID] { items.map(\.id) }
}

/// Groups the tray's screenshots into stacks. Nothing is stored: the grouping is worked out from the items each time.
public enum TrayStacks {
    /// Neighbours this close (seconds) belong to the same stack (Isaac 2026-10-05: 2 minutes).
    public static let gap: TimeInterval = 120

    /// Island's captures (and their edited copies) and macOS screenshots (and theirs). Never a recording.
    public static func isScreenshot(_ item: TrayItem) -> Bool {
        item.isImageFile && (item.name.hasPrefix("Island Capture") || ScreenshotFiles.isScreenshot(filename: item.name))
    }

    /// `items` in tray order, newest first. A screenshot joins the run before it when that one is a screenshot added no
    /// more than `gap` apart; any other item, or a longer gap, starts a new group.
    public static func entries(_ items: [TrayItem]) -> [TrayEntry] {
        var result: [TrayEntry] = []
        var run: [TrayItem] = []
        func flush() {
            if run.count >= 2 { result.append(.stack(run)) } else if let one = run.first { result.append(.single(one)) }
            run = []
        }
        for item in items {
            guard isScreenshot(item) else {
                flush()
                result.append(.single(item))
                continue
            }
            if let last = run.last, abs(last.addedAt.timeIntervalSince(item.addedAt)) <= gap {
                run.append(item)
            } else {
                flush()
                run = [item]
            }
        }
        flush()
        return result
    }

    // MARK: Open stacks

    /// A stack is open when any of its ids is in `open`, so a capture joining it, or its newest one leaving, keeps it
    /// open.
    public static func isOpen(_ entry: TrayEntry, in open: Set<UUID>) -> Bool {
        entry.ids.contains(where: open.contains)
    }

    /// `open` with every id of `entry` added.
    public static func opening(_ entry: TrayEntry, in open: Set<UUID>) -> Set<UUID> {
        open.union(entry.ids)
    }

    /// `open` with every id of `entry` taken out.
    public static func closing(_ entry: TrayEntry, in open: Set<UUID>) -> Set<UUID> {
        open.subtracting(entry.ids)
    }

    /// After the tray changes: every id of each stack that is still open (newcomers included), and nothing else, so
    /// an id left behind can never reopen a stack later.
    public static func pruned(_ open: Set<UUID>, entries: [TrayEntry]) -> Set<UUID> {
        var kept = Set<UUID>()
        for entry in entries {
            if case .stack = entry, isOpen(entry, in: open) { kept.formUnion(entry.ids) }
        }
        return kept
    }
}
