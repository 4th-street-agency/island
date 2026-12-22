import Foundation

/// One live activity or notice drawn small: since Isaac 2026-11-11 one menu bar item each (`EdgeChips.menuBar`), no
/// longer a pill on the edge rail. The name stays from Edge Rail step 3.
public struct EdgeChip: Equatable, Sendable {
    public var id: String
    public var kind: ActivityKind
    public var symbol: String?
    public var tintHex: String?
    public var progress: Double?
    /// The activity's subtitle when it is short enough to sit in the chip ("12m", "4:12", "30s"); nil otherwise.
    public var value: String?
    /// Everything the chip says, the menu bar item's tooltip.
    public var text: String
    /// The VoiceOver label, the activity's own ("Timer, 4:59").
    public var spokenLabel: String
    /// The tool a click opens; nil when the kind has no card.
    public var tool: EdgeRailTool?
}

public enum EdgeChips {
    /// The longest subtitle that fits a chip as its value.
    static let valueLimit = 5

    /// The id of the HUD Island shows for a level a trackpad slide or the Mute corner set. The native Dynamic Island
    /// shows only key presses, never a level set in code, so this HUD is never left to it.
    public static let trackpadHUDID = "hud.trackpad"

    /// The chips in two groups, which `menuBar` reads (Isaac 2026-11-11): `above`, the waiting one (a notice, or a
    /// primary that is not ongoing: a peek, an agent waiting, the pre-break countdown, a capture card), and `below`
    /// (every ongoing activity, highest first, one per kind, never the one in `above`; `menuBar` cuts them). With a
    /// native Dynamic Island on a rail display, the kinds that island already shows are dropped (Isaac 2026-11-10:
    /// "this variant of the bar should drop any activities that conflict with what the native dynamic island already
    /// covers"). The names are the edge rail's, from Edge Rail step 3.
    public static func make(primary: LiveActivity?, ranked: [LiveActivity],
                            nativeIsland: Bool) -> (above: [EdgeChip], below: [EdgeChip]) {
        let kept: (LiveActivity) -> Bool = { !(nativeIsland && isCoveredByNativeIsland($0)) }
        var above: [EdgeChip] = []
        var shownAbove: String?
        if let primary, primary.isNotice || !primary.isOngoing {
            if kept(primary) {
                above = [chip(primary)]
                shownAbove = primary.id
            } else if let next = ranked.first(where: { !$0.isOngoing && !$0.isNotice && $0.id != primary.id && kept($0) }) {
                // A dropped primary (the native island has it) leaves the best waiting activity above. Notices stay
                // out so their clocks, started by `primary`, stay right.
                above = [chip(next)]
                shownAbove = next.id
            }
        }
        var below: [EdgeChip] = []
        var kinds = Set<ActivityKind>()
        for activity in ranked {
            guard activity.isOngoing, activity.id != shownAbove, kept(activity), kinds.insert(activity.kind).inserted else { continue }
            below.append(chip(activity))
        }
        return (above, below)
    }

    /// The menu bar items, left to right (Isaac 2026-11-11: live activities move from the rail to the menu bar, one
    /// item each). Urgent rightmost (final review 2026-11-11, Isaac's ruling): macOS hides the leftmost status items
    /// first when the menu bar runs out of room, and on a rail only display the menu bar is the one place a waiting
    /// agent or a notice shows. So the row reads `make`'s below chips lowest ranked first, then the other waiting
    /// agents, then `make`'s above chip nearest the system items. At most `max`: the lowest ranked ongoing ones go
    /// first, then the lowest waiting agents, never the above chip. The waiting agents (`.agentWaiting`, neither
    /// ongoing nor a notice) come from `ranked`, so a peek no longer pushes one out and no notice clock starts.
    /// Activities in `covered` are left out, a covered primary counting as none: a waiting prompt's item stands for its
    /// session, whose own items would jump to the terminal (Isaac 2026-12-22: "build both with the menu bar change").
    public static func menuBar(primary: LiveActivity?, ranked: [LiveActivity], nativeIsland: Bool,
                               covered: Set<String> = [], max: Int = 3) -> [EdgeChip] {
        let primary = primary.flatMap { covered.contains($0.id) ? nil : $0 }
        let ranked = ranked.filter { !covered.contains($0.id) }
        let chips = make(primary: primary, ranked: ranked, nativeIsland: nativeIsland)
        let above = Set(chips.above.map(\.id))
        let waiting = ranked.filter {
            $0.kind == .agentWaiting && !$0.isOngoing && !$0.isNotice && !above.contains($0.id)
                && !(nativeIsland && isCoveredByNativeIsland($0))
        }
        // Most urgent first, cut, then turned so the most urgent is rightmost.
        return Array((chips.above + waiting.map(chip) + chips.below).prefix(Swift.max(0, max)).reversed())
    }

    /// What a Dynamic Island already shows: volume and brightness, Bluetooth and AirPods, charging and low battery,
    /// Now Playing and the Focus change (the posted notice `id == "focus"`). Not a level a trackpad slide set
    /// (`trackpadHUDID`): the native island shows only key presses (osd REPORT.md, 2026-12-13).
    static func isCoveredByNativeIsland(_ activity: LiveActivity) -> Bool {
        switch activity.kind {
        case .hud: return activity.id != trackpadHUDID
        case .accessory, .charging, .nowPlaying: return true
        default: return activity.id == "focus"
        }
    }

    private static func chip(_ activity: LiveActivity) -> EdgeChip {
        let subtitle = activity.subtitle.flatMap { $0.isEmpty ? nil : $0 }
        let value = subtitle.flatMap { $0.count <= valueLimit ? $0 : nil }
        // An untitled activity leads with its kind: the timer's "4:59" reads "Timer · 4:59".
        let lead = activity.title.flatMap { $0.isEmpty ? nil : $0 } ?? (subtitle == nil ? nil : activity.kind.spokenName)
        let words = [lead, subtitle].compactMap { $0 }
        let tab = activity.kind.clickTab ?? activity.kind.tab
        let tool = tab.flatMap { tab in EdgeRailTool.allCases.first { $0.tab == tab } }
        return EdgeChip(id: activity.id, kind: activity.kind, symbol: activity.symbol ?? tool?.symbol, tintHex: activity.tintHex,
                        progress: activity.progress, value: value,
                        text: words.isEmpty ? activity.kind.spokenName : words.joined(separator: " · "),
                        spokenLabel: activity.spokenLabel(), tool: tool)
    }
}
