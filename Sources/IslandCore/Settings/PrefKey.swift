import Foundation

/// Every preference Island stores, by its UserDefaults key. Each one belongs to a Settings page (`SettingsPage.placement`).
public enum PrefKey: String, CaseIterable, Sendable {
    case expandOnHover = "island.expandOnHover"
    case hoverDelay = "island.hoverDelay"
    case display = "island.display"
    /// The name of the display chosen in "Show the island on", so its row can still say which one while it is unplugged.
    case displayName = "island.displayName"
    /// Where the island sits on each display, `PlacementStore` ("UUID=right,UUID=top"); "" is every display's default.
    case placements = "island.placements"
    /// Where the rail's handle sits on each display, `EdgeAnchorStore` ("UUID=0.42"), set by dragging the tab
    /// (Isaac 2026-11-11); "" is the middle everywhere.
    case edgeAnchors = "island.edgeAnchors"
    case hideInFullScreen = "island.hideInFullScreen"
    case hideFromScreenCapture = "island.hideFromScreenCapture"
    case contrastOutline = "island.contrastOutline"
    case glassPanel = "island.glassPanel"
    /// What a notification title too long for its pill does: "scroll" (ticker) or "icon" (symbol only), `LongTitleMode`.
    case longTitles = "island.longTitles"
    case welcome = "island.welcome"
    case mediaEnabled = "media.enabled"
    case mediaPeekOnChange = "media.peekOnChange"
    case calendarEnabled = "calendar.enabled"
    case calendarLeadMinutes = "calendar.leadMinutes"
    case claudeEnabled = "agents.claude"
    case codexEnabled = "agents.codex"
    case cursorEnabled = "agents.cursor"
    /// Antigravity CLI quota from `agy usage` (2026-12-09).
    case antigravityEnabled = "agents.antigravity"
    /// Grok Bot's weekly plan usage from its own cache (2026-12-09).
    case grokBotEnabled = "agents.grokBot"
    /// Peek "done" when a session that worked at least a minute finishes.
    case agentsDoneNotice = "agents.doneNotice"
    case screenshotsToTray = "tray.screenshots"
    case downloadsEnabled = "tray.downloads"
    case dropWhileDragging = "tray.dropWhileDragging"
    case clipboardEnabled = "clipboard.enabled"
    case clipboardRetentionDays = "clipboard.retentionDays"
    case clipboardIgnoredApps = "clipboard.ignoredApps"
    // Capture (2026-10-05). Shortcuts are `CaptureShortcut.stored` ("21:2560"), "" when off; card seconds 0 is
    // "Until I close it"; the save folder "" is the macOS screenshot folder.
    case captureShortcutFullscreen = "capture.shortcut.fullscreen"
    case captureShortcutArea = "capture.shortcut.area"
    case captureShortcutMenu = "capture.shortcut.menu"
    case captureShortcutRetake = "capture.shortcut.retake"
    case captureShortcutRecord = "capture.shortcut.record"
    case captureShortcutMarkup = "capture.shortcut.markup"
    /// Live markup's last tool (a `MarkTool` raw value), colour (0 to 3) and Keep (Isaac 2026-12-21).
    case captureMarkupTool = "capture.markup.tool"
    case captureMarkupColor = "capture.markup.color"
    case captureMarkupKeep = "capture.markup.keep"
    // Screen recording (2026-10-26): what a recording takes in, and where the face bubble was left ("x,y").
    case captureRecordMicrophone = "capture.record.microphone"
    case captureRecordSystemAudio = "capture.record.systemAudio"
    case captureRecordCamera = "capture.record.camera"
    case captureBubbleOrigin = "capture.bubble.origin"
    case captureFreeze = "capture.freeze"
    case captureWindowShadow = "capture.windowShadow"
    case captureHideDesktopIcons = "capture.hideDesktopIcons"
    case captureCopy = "capture.copy"
    case captureCardSeconds = "capture.cardSeconds"
    case captureSaveFolder = "capture.saveFolder"
    /// `CaptureArea.stored`, for Retake.
    case captureLastArea = "capture.lastArea"
    case hudEnabled = "hud.enabled"
    case hudHideSystem = "hud.hideSystem"
    case hudShowFocus = "hud.showFocus"
    case powerAlerts = "power.alerts"
    case lowBatteryThreshold = "power.lowThreshold"
    case accessoriesEnabled = "accessories.enabled"
    case timerDefaultMinutes = "timer.defaultMinutes"
    case airPodsMaxColor = "accessories.airPodsMaxColor"
    /// The editor's last picked tool, a `MarkTool` raw value (2026-10-07).
    case annotateLastTool = "annotate.lastTool"
    /// Each tool's last colour, width and styles, `MarkToolStyle.store` JSON (2026-10-07).
    case annotateStyles = "annotate.styles"
    // Settings > General > Features (2026-10-06): off stops a feature and hides it.
    case featureNowPlaying = "feature.nowPlaying"
    case featureCalendar = "feature.calendar"
    case featureAgents = "feature.agents"
    case featureBreaks = "feature.breaks"
    case featureTimer = "feature.timer"
    case featureTray = "feature.tray"
    case featureClipboard = "feature.clipboard"
    case featureCapture = "feature.capture"
    case featureHUD = "feature.hud"
    case featurePower = "feature.power"
    case featureTrackpad = "feature.trackpad"
    // Trackpad edge controls (2026-12-13): which edges and corners act, and how they feel.
    case trackpadVolume = "trackpad.volume"
    case trackpadBrightness = "trackpad.brightness"
    case trackpadTapPlayPause = "trackpad.tapPlayPause"
    case trackpadTapMute = "trackpad.tapMute"
    case trackpadEdgeWidth = "trackpad.edgeWidth"
    /// light, firm or deep: how hard a press arms a gesture.
    case trackpadPressFirmness = "trackpad.pressFirmness"
    /// Window layouts a multi finger double force press lays out; each is off until chosen.
    case trackpadLayoutTwo = "trackpad.layoutTwo"
    case trackpadLayoutThree = "trackpad.layoutThree"
    case trackpadLayoutFour = "trackpad.layoutFour"
    case menuBarIcon = "general.menuBarIcon"
    case railRings = "rail.rings"
    case calendarHidden = "calendar.hidden"
    // Screen breaks (spec 5.1). Lengths are in seconds; snoozes per day 0 is unlimited.
    case breaksEnabled = "breaks.enabled"
    case breaksInterval = "breaks.interval"
    case breaksShortDuration = "breaks.shortDuration"
    case breaksLongEnabled = "breaks.longEnabled"
    case breaksLongEvery = "breaks.longEvery"
    case breaksLongDuration = "breaks.longDuration"
    case breaksEnforcement = "breaks.enforcement"
    case breaksSnoozesPerDay = "breaks.snoozesPerDay"
    case breaksCountdownLead = "breaks.countdownLead"
    case breaksIdleStop = "breaks.idleStop"
    /// Minutes without input that count as time away (focus resets, or a break is taken): 2, 3, 5 or 10.
    case breaksAwayMinutes = "breaks.awayMinutes"
    /// Minutes without input, screen on, that pause the countdown until input comes back: 2, 3 or 5.
    case breaksIdlePauseMinutes = "breaks.idlePauseMinutes"
    case breaksWaitForTyping = "breaks.waitForTyping"
    case breaksTypingQuiet = "breaks.typingQuiet"
    case breaksTypingMaxWait = "breaks.typingMaxWait"
    case breaksSmartPauseCooldown = "breaks.smartPauseCooldown"
    case breaksSmartPauseMeetings = "breaks.smartPauseMeetings"
    case breaksSmartPauseFullScreen = "breaks.smartPauseFullScreen"
    /// A calendar meeting with a join link in progress counts as a call too (with the meetings pause on).
    case breaksSmartPauseCalendar = "breaks.smartPauseCalendar"
    /// Apps that never count as a call (`NotCallApps`): bundle IDs separated by commas (2026-12-03).
    case breaksNotCallApps = "breaks.notCallApps"
    /// Pause what is playing when a break starts, and play it again when it ends.
    case breaksPauseMedia = "breaks.pauseMedia"
    case breaksMessage = "breaks.message"
    /// `BreakBackground` raw value (2026-10-09).
    case breaksBackground = "breaks.background"
    /// `PhotoSource` raw value: where Your photos draws from (2026-12-10).
    case breaksPhotosSource = "breaks.photos.source"
    /// The title of the album chosen when the source is an album.
    case breaksPhotosAlbum = "breaks.photos.album"
    /// `PhotoRotation.stored`.
    case breaksPhotosRotation = "breaks.photos.rotation"
    /// `BreakArtRotation.stored`.
    case breaksArtQueue = "breaks.art.queue"
    /// Whether the landscape slowly zooms over a break (2026-10-09).
    case breaksArtZoom = "breaks.art.zoom"
    /// The last muffle attempt's outcome: "", "allowed" or "denied" (2026-10-09).
    case breaksMufflePermission = "breaks.muffle.permission"
    /// `BreakMusic` raw value; empty until chosen, when `breaks.pauseMedia` decides (2026-10-09).
    case breaksMusic = "breaks.music"
    case breaksSoundStart = "breaks.soundStart"
    case breaksSoundEnd = "breaks.soundEnd"
    case breaksDoubleEscapeSkips = "breaks.doubleEscapeSkips"
    case breaksOvertimeNudge = "breaks.overtimeNudge"
    /// The break live activity: minutes to the next break in the island, or its child circle (round 7).
    case breaksLiveActivity = "breaks.liveActivity"
    /// A small countdown beside the pointer during the pre-break countdown (2026-10-30).
    case breaksPointerCountdown = "breaks.pointerCountdown"
    // Screen break state kept across relaunches: the day (its local noon, seconds since 1970) the counts belong to,
    // today's snoozes and skips, and a manual pause's end (0 when none).
    case breaksStateDay = "breaks.state.day"
    case breaksStateSnoozes = "breaks.state.snoozes"
    case breaksStateSkipped = "breaks.state.skipped"
    case breaksStatePausedUntil = "breaks.state.pausedUntil"
    // The clock's progress, so a relaunch or reinstall keeps the countdown: focus seconds, the upcoming break's
    // number, when the last break was taken, the run of missed breaks, and when this was written (all dates seconds
    // since 1970). Restored only when savedAt is today; the time since then counts as time away.
    case breaksStateFocus = "breaks.state.focus"
    case breaksStateNumber = "breaks.state.number"
    case breaksStateLastTaken = "breaks.state.lastTaken"
    case breaksStateMisses = "breaks.state.misses"
    case breaksStateSavedAt = "breaks.state.savedAt"
    // The first-run tour: finished (never written before the first launch with the tour), and the permissions a
    // feature must not ask for on its own until their Grant button is clicked (`PermissionHold`).
    case onboardingCompleted = "onboarding.completed"
    case heldPermissions = "onboarding.heldPermissions"
}

extension PrefKey {
    public static func captureShortcut(for action: CaptureAction) -> PrefKey {
        switch action {
        case .fullscreen: return .captureShortcutFullscreen
        case .area: return .captureShortcutArea
        case .menu: return .captureShortcutMenu
        case .retake: return .captureShortcutRetake
        case .record: return .captureShortcutRecord
        case .markup: return .captureShortcutMarkup
        }
    }
}
