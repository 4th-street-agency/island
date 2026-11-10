import Foundation

/// A connected display as Island sees it: its CGDirectDisplayID, its name and whether it is the laptop's own panel.
public struct DisplayInfo: Equatable, Sendable {
    public let id: UInt32
    public let name: String
    public let isBuiltIn: Bool

    public init(id: UInt32, name: String, isBuiltIn: Bool) {
        self.id = id
        self.name = name
        self.isBuiltIn = isBuiltIn
    }
}

/// Settings, General, "Show the island on" (`PrefKey.display`): "main", "builtin", "all" or a CGDirectDisplayID.
public enum DisplayChoice {
    public static let main = "main"
    public static let builtIn = "builtin"
    public static let all = "all"

    public static func showsOnAll(_ choice: String) -> Bool { choice == all }

    /// The displays that get an island, in screen order (the first screen is the menu bar display). "main" (or
    /// nothing stored) is the first screen; "builtin" the laptop panel, else the first; "all" every screen; a display
    /// ID that display, else the first, so a chosen display that is unplugged falls back to the main one. No screens
    /// (briefly, with the lid closed and a display unplugged) is no islands.
    public static func islands(for choice: String, screens: [DisplayInfo]) -> [UInt32] {
        guard let first = screens.first else { return [] }
        switch choice {
        case all:
            return screens.map(\.id)
        case builtIn:
            return [(screens.first(where: \.isBuiltIn) ?? first).id]
        default:
            if let id = UInt32(choice), screens.contains(where: { $0.id == id }) { return [id] }
            return [first.id]
        }
    }
}

/// The display whose island follows the pointer: its hover, its press and the open panel.
public struct ActiveDisplay: Equatable, Sendable {
    public private(set) var id: UInt32?
    /// How many islands there were at the last change, so a lone island moving is told apart from the active one of
    /// several going away and leaving one.
    private var islandCount = 0

    public init(id: UInt32? = nil) {
        self.id = id
    }

    /// The pointer entered, clicked or dragged onto the island on `display`. True when the active display changed.
    @discardableResult
    public mutating func pointerReached(_ display: UInt32, islands: [UInt32]) -> Bool {
        guard islands.contains(display), id != display else { return false }
        id = display
        return true
    }

    /// Opening from a shortcut, the menu bar item or a debug URL: the island on the display under the pointer, else
    /// the active one stays. True when the active display changed.
    @discardableResult
    public mutating func opening(underPointer: UInt32?, islands: [UInt32]) -> Bool {
        guard let underPointer else { return false }
        return pointerReached(underPointer, islands: islands)
    }

    /// The islands changed: a display connected or went away, or the choice changed. An active display that keeps
    /// its island stays; otherwise the one under the pointer becomes active, else the first island. True when an
    /// active display went away, so the open panel closes. A lone island that moves (one island before and one
    /// after) closes nothing (the island follows its display as it always has); one of several leaving a single
    /// island elsewhere does close it, so the panel never jumps.
    @discardableResult
    public mutating func islandsChanged(_ islands: [UInt32], underPointer: UInt32?) -> Bool {
        let wasLone = islandCount == 1
        islandCount = islands.count
        if let id, islands.contains(id) { return false }
        let lost = id != nil && !(wasLone && islands.count == 1)
        id = underPointer.flatMap { islands.contains($0) ? $0 : nil } ?? islands.first
        return lost
    }
}

/// Where the panel goes when it opens from a shortcut, the menu bar item or a debug URL while some displays have the
/// edge rail (final review 2026-11-10). `ActiveDisplay.opening` only knows displays with a top island, so a pointer on
/// a rail display would open the panel on the other display: the rail under the pointer takes it instead, as its tool's
/// card. With no top island anywhere the first rail takes it. Nil leaves it to the top island.
public enum PanelRoute {
    public static func rail(underPointer: UInt32?, rails: [UInt32], islands: [UInt32]) -> UInt32? {
        if let underPointer, rails.contains(underPointer) { return underPointer }
        return islands.isEmpty ? rails.first : nil
    }
}

/// One row of the "Show the island on" picker.
public struct DisplayPickerRow: Equatable, Sendable, Identifiable {
    public let tag: String
    public let title: String
    public var id: String { tag }

    public init(tag: String, title: String) {
        self.tag = tag
        self.title = title
    }
}

/// The rows of the "Show the island on" picker: the three fixed choices, each connected display by name (a second
/// display of the same name gets " 2", a third " 3"), and a row for a stored display that is not connected, so the
/// picker never shows a blank choice.
public enum DisplayPickerRows {
    /// The fallback name for a disconnected display whose name was never stored.
    public static let unnamed = "Display"

    public static func rows(screens: [DisplayInfo], stored: String, storedName: String) -> [DisplayPickerRow] {
        var rows = [DisplayPickerRow(tag: DisplayChoice.main, title: "Main display"),
                    DisplayPickerRow(tag: DisplayChoice.builtIn, title: "Built-in display"),
                    DisplayPickerRow(tag: DisplayChoice.all, title: "All displays")]
        var seen: [String: Int] = [:]
        for screen in screens {
            let count = (seen[screen.name] ?? 0) + 1
            seen[screen.name] = count
            rows.append(DisplayPickerRow(tag: String(screen.id), title: count == 1 ? screen.name : "\(screen.name) \(count)"))
        }
        if let id = UInt32(stored), !screens.contains(where: { $0.id == id }) {
            let name = storedName.isEmpty ? unnamed : storedName
            rows.append(DisplayPickerRow(tag: stored, title: "\(name) (disconnected)"))
        }
        return rows
    }
}
