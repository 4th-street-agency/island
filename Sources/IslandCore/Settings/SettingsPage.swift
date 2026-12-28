import Foundation

/// The Settings window's sidebar pages, in order (redesign 2026-10-01, spec 4.6). Each control sits on the page of
/// the feature it changes, and every preference belongs to exactly one page (`placement(of:)`).
public enum SettingsPage: String, CaseIterable, Identifiable, Sendable {
    case general, island, nowPlaying, calendar, agents, breaks, timer, tray, capture, hud, trackpad, power, about

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .general: return "General"
        case .island: return "Island"
        case .nowPlaying: return "Now Playing"
        case .calendar: return "Calendar"
        case .agents: return "Agents"
        case .breaks: return "Breaks"
        case .timer: return "Timer and keep awake"
        case .tray: return "Tray and clipboard"
        case .capture: return "Capture"
        case .hud: return "Volume and brightness"
        case .trackpad: return "Trackpad"
        case .power: return "Power and AirPods"
        case .about: return "About"
        }
    }

    /// The sidebar and header icon, white in a rounded square of `tintHex` the way System Settings draws them.
    public var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .island: return "capsule.fill"
        case .nowPlaying: return "music.note"
        case .calendar: return "calendar"
        case .agents: return "sparkles"
        case .breaks: return IslandSymbols.screenBreak
        case .timer: return "timer"
        case .tray: return "tray.full.fill"
        case .capture: return "camera.viewfinder"
        case .hud: return "speaker.wave.2.fill"
        case .trackpad: return "hand.point.up.left.fill"
        case .power: return "battery.100percent.bolt"
        case .about: return "info.circle.fill"
        }
    }

    public var tintHex: String {
        switch self {
        case .general: return "#8E8E93"
        case .island: return "#3A3A3C"
        case .nowPlaying: return "#FF2D55"
        case .calendar: return "#FF3B30"
        case .agents: return "#AF52DE"
        case .breaks: return "#30B0C7"
        case .timer: return "#FF9500"
        case .tray: return "#007AFF"
        case .capture: return "#32ADE6"
        case .hud: return "#5856D6"
        case .trackpad: return "#A2845E"
        case .power: return "#34C759"
        case .about: return "#636366"
        }
    }

    /// The one sentence under the page title saying what the feature does. Trackpad is the one page with none: its
    /// rows are labels only.
    public var summary: String {
        switch self {
        case .general: return "Where the island shows, when it starts, and how you reach Settings."
        case .island: return "How the island looks, and how it opens into the panel."
        case .nowPlaying: return "What is playing, as artwork and a waveform in the island."
        case .calendar: return "Your next meeting, counted down in the island with a Join button."
        case .agents: return "Claude Code, Codex and Cursor sessions, and an alert when one needs you."
        case .breaks: return "Short breaks from the screen after focused time, and a longer one now and then."
        case .timer: return "A countdown from 1 to 60 minutes, and a way to keep this Mac awake."
        case .tray: return "Files dropped on the island, new screenshots, downloads and what you copy."
        case .capture: return "Screenshots of an area, a window or the screen, kept in the tray and on the clipboard."
        case .hud: return "Volume and brightness levels in the island, in place of the macOS overlay."
        case .trackpad: return ""
        case .power: return "Charging, low battery and headphones as they connect, with battery levels."
        case .about: return "A Dynamic Island for the Mac menu bar, made by 4th Street."
        }
    }

    /// The preferences this page shows a control for.
    public var controlKeys: [PrefKey] {
        PrefKey.allCases.filter { Self.placement(of: $0) == .control(self) }
    }
}

/// Where a preference lives in Settings.
public enum SettingsPlacement: Equatable, Sendable {
    /// A control on this page writes it.
    case control(SettingsPage)
    /// State or tuning the page's feature keeps for itself, with no control.
    case stored(SettingsPage)

    public var page: SettingsPage {
        switch self {
        case .control(let page), .stored(let page): return page
        }
    }

    public var hasControl: Bool {
        if case .control = self { return true }
        return false
    }
}

extension SettingsPage {
    /// The page that owns a preference. Exhaustive, so a new `PrefKey` does not build until it is given a page.
    public static func placement(of key: PrefKey) -> SettingsPlacement {
        switch key {
        case .display, .placements, .hideInFullScreen, .hideFromScreenCapture, .welcome, .menuBarIcon, .railRings,
             .featureNowPlaying, .featureCalendar, .featureAgents, .featureBreaks, .featureTimer, .featureTray,
             .featureClipboard, .featureCapture, .featureHUD, .featureTrackpad, .featurePower:
            return .control(.general)
        case .onboardingCompleted, .heldPermissions, .displayName, .edgeAnchors:
            return .stored(.general)
        case .expandOnHover, .hoverDelay, .contrastOutline, .glassPanel, .longTitles:
            return .control(.island)
        case .mediaEnabled, .mediaPeekOnChange:
            return .control(.nowPlaying)
        case .calendarEnabled, .calendarLeadMinutes, .calendarHidden:
            return .control(.calendar)
        case .claudeEnabled, .codexEnabled, .cursorEnabled, .antigravityEnabled, .grokBotEnabled, .agentsDoneNotice:
            return .control(.agents)
        case .breaksEnabled, .breaksInterval, .breaksShortDuration, .breaksLongEnabled, .breaksLongEvery,
             .breaksLongDuration, .breaksEnforcement, .breaksSnoozesPerDay, .breaksDoubleEscapeSkips,
             .breaksWaitForTyping, .breaksSmartPauseMeetings, .breaksSmartPauseFullScreen, .breaksAwayMinutes,
             .breaksIdlePauseMinutes, .breaksSmartPauseCalendar, .breaksNotCallApps, .breaksMusic,
             .breaksLiveActivity, .breaksCountdownLead, .breaksOvertimeNudge, .breaksSoundStart, .breaksSoundEnd,
             .breaksMessage, .breaksBackground, .breaksArtZoom, .breaksPointerCountdown,
             .breaksPhotosSource, .breaksPhotosAlbum:
            return .control(.breaks)
        case .breaksIdleStop, .breaksTypingQuiet, .breaksTypingMaxWait, .breaksSmartPauseCooldown,
             .breaksStateDay, .breaksStateSnoozes, .breaksStateSkipped, .breaksStatePausedUntil, .breaksStateFocus,
             .breaksStateNumber, .breaksStateLastTaken, .breaksStateMisses, .breaksStateSavedAt,
             .breaksArtQueue, .breaksPhotosRotation, .breaksMufflePermission, .breaksPauseMedia:
            return .stored(.breaks)
        case .timerDefaultMinutes:
            return .control(.timer)
        case .screenshotsToTray, .downloadsEnabled, .dropWhileDragging, .clipboardEnabled, .clipboardRetentionDays,
             .clipboardIgnoredApps:
            return .control(.tray)
        case .captureShortcutFullscreen, .captureShortcutArea, .captureShortcutMenu, .captureShortcutRetake,
             .captureShortcutRecord, .captureRecordMicrophone, .captureRecordSystemAudio, .captureRecordCamera,
             .captureFreeze, .captureWindowShadow, .captureHideDesktopIcons, .captureCopy, .captureCardSeconds,
             .captureSaveFolder, .captureShortcutMarkup:
            return .control(.capture)
        case .captureLastArea, .annotateLastTool, .annotateStyles, .captureBubbleOrigin, .captureMarkupTool,
             .captureMarkupColor, .captureMarkupKeep:
            return .stored(.capture)
        case .hudEnabled, .hudHideSystem, .hudShowFocus:
            return .control(.hud)
        case .trackpadVolume, .trackpadBrightness, .trackpadTapPlayPause, .trackpadTapMute,
             .trackpadEdgeWidth, .trackpadPressFirmness, .trackpadLayoutTwo, .trackpadLayoutThree, .trackpadLayoutFour:
            return .control(.trackpad)
        case .powerAlerts, .lowBatteryThreshold, .accessoriesEnabled, .airPodsMaxColor:
            return .control(.power)
        }
    }
}
