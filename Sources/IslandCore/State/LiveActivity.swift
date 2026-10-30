import Foundation

public enum PanelTab: String, CaseIterable, Sendable, Codable {
    case media, timer, breaks, calendar, agents, tray, clipboard

    /// The tabs shown as icons on the left of the panel header. The Timer and Breaks pages have none: they open
    /// from their icons on the right of the header (and from their activities in the island).
    public static let tabBarCases: [PanelTab] = allCases.filter { $0 != .timer && $0 != .breaks }
}

public enum ActivityKind: String, CaseIterable, Sendable, Codable {
    case hud, trayDrop, agentWaiting, screenBreak, meeting, notice, charging, accessory, screenshot, agentDone
    case timer, download, nowPlaying, keepAwake

    /// Higher wins. Transient peeks outrank what they interrupt, then expire and give the island back.
    public var defaultPriority: Int {
        switch self {
        case .hud: return 100
        case .trayDrop: return 95
        case .agentWaiting: return 90
        case .screenBreak: return 85
        case .meeting: return 80
        case .notice, .charging, .accessory, .screenshot, .agentDone: return 70
        case .timer: return 60
        case .download: return 50
        case .nowPlaying: return 40
        case .keepAwake: return 30
        }
    }

    /// Ongoing kinds run for minutes or more, so a second one can sit beside the island as its child circle (spec
    /// 4.4). The rest are transient (alerts, peeks, the HUD, the drop target, countdowns) and are never children.
    /// The screen break kind is transient by default (the pre-break countdown); its live activity opts in.
    public var isOngoingByDefault: Bool {
        switch self {
        case .nowPlaying, .timer, .keepAwake, .download, .meeting: return true
        default: return false
        }
    }

    /// The panel tab to open when the island is clicked while showing this activity.
    public var tab: PanelTab? {
        switch self {
        case .nowPlaying: return .media
        case .meeting: return .calendar
        case .agentWaiting, .agentDone: return .agents
        case .download, .screenshot, .trayDrop: return .tray
        default: return nil
        }
    }
}

extension ActivityKind {
    /// The tab opening the island on this activity shows (a click, a hover or a swipe down): the activity's own tab,
    /// the Timer page for a timer and the Breaks page for a screen break (see `IslandStateMachine`).
    public var clickTab: PanelTab? {
        switch self {
        case .timer: return .timer
        case .screenBreak: return .breaks
        default: return tab
        }
    }
}

extension ActivityKind {
    /// What VoiceOver calls an activity of this kind, before its own title and value.
    public var spokenName: String {
        switch self {
        case .hud: return "Level"
        case .trayDrop: return "Tray"
        case .agentWaiting, .agentDone: return "Agent"
        case .screenBreak: return "Breaks"
        case .meeting: return "Meeting"
        case .notice: return "Notice"
        case .charging: return "Battery"
        case .accessory: return "Accessory"
        case .screenshot: return "Capture"
        case .timer: return "Timer"
        case .download: return "Download"
        case .nowPlaying: return "Now Playing"
        case .keepAwake: return "Keep Awake"
        }
    }
}

public struct LiveActivity: Identifiable, Equatable, Sendable {
    public enum Presentation: String, Sendable {
        case compact, compactWide, peek, card
    }

    public var id: String
    public var kind: ActivityKind
    public var presentation: Presentation
    public var priority: Int
    public var startedAt: Date
    public var expiresAt: Date?
    public var title: String?
    public var subtitle: String?
    public var symbol: String?
    public var tintHex: String?
    /// 0...1 draws a ring or level bar; nil means none.
    public var progress: Double?
    /// A bundled spinning video (AccessoryVideos/<name>.mp4) to show instead of `symbol`, when present.
    public var videoName: String?
    /// Whether it may show as the island's child circle beside another activity. A peek never does.
    public var isOngoing: Bool
    /// In notch style it never takes the island's pill: it shows as the child circle beside whatever the island shows,
    /// or beside the bare notch when nothing else is live (the break live activity, Isaac 2026-10-30).
    public var preferSideCircle: Bool
    /// A click on the collapsed island does something of its own for it (jump to the agent, cancel the countdown,
    /// open System Settings), so hovering never opens the panel over it (`IslandStateMachine`).
    public var clickActionable: Bool

    public init(id: String, kind: ActivityKind, presentation: Presentation, startedAt: Date,
                expiresAt: Date? = nil, title: String? = nil, subtitle: String? = nil,
                symbol: String? = nil, tintHex: String? = nil, progress: Double? = nil,
                priority: Int? = nil, videoName: String? = nil, ongoing: Bool? = nil,
                preferSideCircle: Bool = false, clickActionable: Bool = false) {
        self.id = id
        self.kind = kind
        self.presentation = presentation
        self.priority = priority ?? kind.defaultPriority
        self.startedAt = startedAt
        self.expiresAt = expiresAt
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.tintHex = tintHex
        self.progress = progress
        self.videoName = videoName
        self.isOngoing = presentation != .peek && presentation != .card && (ongoing ?? kind.isOngoingByDefault)
        self.preferSideCircle = preferSideCircle
        self.clickActionable = clickActionable
    }

    public var shapeKind: IslandShapeKind {
        switch presentation {
        case .compact: return .compact
        case .compactWide: return .compactWide
        case .peek: return .peek
        case .card: return .captureCard
        }
    }

    /// A notice that shows for a moment: a peek, or a timed compact such as a headset connecting. Not the HUD, which
    /// is live feedback, and not the capture card. The arbiter ranks notices above ongoing activities and lets them
    /// wait their turn behind higher ones (`ActivityArbiter.noticePriority`).
    public var isNotice: Bool {
        expiresAt != nil && !isOngoing && presentation != .card && kind != .hud
    }

    /// The VoiceOver label: the kind, then the title and the value ("Timer, 12:34", "Now Playing, Song"). `title`
    /// stands in for an activity that keeps its title elsewhere (Now Playing's track).
    public func spokenLabel(title override: String? = nil) -> String {
        [kind.spokenName, override ?? title, subtitle]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
    }

    public func isExpired(at now: Date) -> Bool {
        guard let expiresAt else { return false }
        return expiresAt <= now
    }
}

public enum ActivityUpdate: Equatable, Sendable {
    case upsert(LiveActivity)
    case remove(id: String)
}
