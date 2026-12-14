import Foundation

/// Settings > General > Features (Isaac 2026-10-06, option A). One switch per feature: off stops the feature and
/// hides its panel tab, its header icon and its Settings page. Separate from each page's own "on" control, which
/// pauses the feature but keeps it in view.
public enum FeatureSwitch: String, CaseIterable, Identifiable, Sendable {
    case nowPlaying, calendar, agents, breaks, timer, tray, clipboard, capture, hud, trackpad, power

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .tray: return "Tray"
        case .clipboard: return "Clipboard"
        default: return page.title
        }
    }

    public var prefKey: PrefKey {
        switch self {
        case .nowPlaying: return .featureNowPlaying
        case .calendar: return .featureCalendar
        case .agents: return .featureAgents
        case .breaks: return .featureBreaks
        case .timer: return .featureTimer
        case .tray: return .featureTray
        case .clipboard: return .featureClipboard
        case .capture: return .featureCapture
        case .hud: return .featureHUD
        case .trackpad: return .featureTrackpad
        case .power: return .featurePower
        }
    }

    /// The panel tabs this feature owns.
    public var tabs: [PanelTab] {
        switch self {
        case .nowPlaying: return [.media]
        case .calendar: return [.calendar]
        case .agents: return [.agents]
        case .breaks: return [.breaks]
        case .timer: return [.timer]
        case .tray: return [.tray]
        case .clipboard: return [.clipboard]
        case .capture, .hud, .trackpad, .power: return []
        }
    }

    /// The Settings page this feature's controls are on. Tray and Clipboard share one.
    public var page: SettingsPage {
        switch self {
        case .nowPlaying: return .nowPlaying
        case .calendar: return .calendar
        case .agents: return .agents
        case .breaks: return .breaks
        case .timer: return .timer
        case .tray, .clipboard: return .tray
        case .capture: return .capture
        case .hud: return .hud
        case .trackpad: return .trackpad
        case .power: return .power
        }
    }

    /// The switches that are on, read through `isOn` (the app passes its preferences).
    public static func enabled(_ isOn: (PrefKey) -> Bool) -> Set<FeatureSwitch> {
        Set(allCases.filter { isOn($0.prefKey) })
    }

    public static func hiddenTabs(enabled: Set<FeatureSwitch>) -> Set<PanelTab> {
        Set(allCases.filter { !enabled.contains($0) }.flatMap(\.tabs))
    }

    /// The sidebar pages: a feature's page shows while any switch on it is on.
    public static func visiblePages(enabled: Set<FeatureSwitch>) -> [SettingsPage] {
        SettingsPage.allCases.filter { page in
            let owners = allCases.filter { $0.page == page }
            return owners.isEmpty || owners.contains(where: enabled.contains)
        }
    }
}
