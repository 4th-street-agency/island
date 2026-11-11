import Foundation

/// One chip on the edge rail (Edge Rail step 3, 2026-11-11): a live activity or a notice drawn small as a pill on the
/// rail's column at the screen edge (Isaac 2026-11-11), instead of popping out into the screen.
public struct EdgeChip: Equatable, Sendable {
    public var id: String
    public var kind: ActivityKind
    public var symbol: String?
    public var tintHex: String?
    public var progress: Double?
    /// The activity's subtitle when it is short enough to sit in the chip ("12m", "4:12", "30s"); nil otherwise.
    public var value: String?
    /// Everything the chip says, shown in the rail's label while the pointer is over it.
    public var text: String
    /// The VoiceOver label, the activity's own ("Timer, 4:59").
    public var spokenLabel: String
    public var isNotice: Bool
    /// The tool a click opens; nil when the kind has no card.
    public var tool: EdgeRailTool?
}

public enum EdgeChips {
    /// The longest subtitle that fits a 40 pt chip as its value.
    static let valueLimit = 5

    /// The chips for a rail: `above` the handle (a notice, or a primary that is not ongoing: a peek, an agent waiting,
    /// the pre-break countdown, a capture card) and `below` it (up to `maxBelow` ongoing activities, highest first, one
    /// per kind, never the one shown above). On a rail whose display has a native Dynamic Island, the kinds that island
    /// already shows are dropped (Isaac 2026-11-10: "this variant of the bar should drop any activities that conflict
    /// with what the native dynamic island already covers"). A top island on another display keeps them.
    public static func make(primary: LiveActivity?, ranked: [LiveActivity], nativeIsland: Bool,
                            maxBelow: Int = 2) -> (above: [EdgeChip], below: [EdgeChip]) {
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
        for activity in ranked where below.count < maxBelow {
            guard activity.isOngoing, activity.id != shownAbove, kept(activity), kinds.insert(activity.kind).inserted else { continue }
            below.append(chip(activity))
        }
        return (above, below)
    }

    /// What a Dynamic Island already shows: volume and brightness, Bluetooth and AirPods, charging and low battery,
    /// Now Playing and the Focus change (the posted notice `id == "focus"`).
    static func isCoveredByNativeIsland(_ activity: LiveActivity) -> Bool {
        switch activity.kind {
        case .hud, .accessory, .charging, .nowPlaying: return true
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
                        spokenLabel: activity.spokenLabel(), isNotice: activity.isNotice, tool: tool)
    }
}
