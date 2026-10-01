import Foundation
import IslandCore

enum PrefKey: String, CaseIterable {
    case expandOnHover = "island.expandOnHover"
    case hoverDelay = "island.hoverDelay"
    case display = "island.display"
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
    case screenshotsToTray = "tray.screenshots"
    case downloadsEnabled = "tray.downloads"
    case dropWhileDragging = "tray.dropWhileDragging"
    case clipboardEnabled = "clipboard.enabled"
    case clipboardRetentionDays = "clipboard.retentionDays"
    case clipboardIgnoredApps = "clipboard.ignoredApps"
    case hudEnabled = "hud.enabled"
    case hudHideSystem = "hud.hideSystem"
    case powerAlerts = "power.alerts"
    case lowBatteryThreshold = "power.lowThreshold"
    case accessoriesEnabled = "accessories.enabled"
    case timerDefaultMinutes = "timer.defaultMinutes"
    case airPodsMaxColor = "accessories.airPodsMaxColor"
    case menuBarIcon = "general.menuBarIcon"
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
    case breaksWaitForTyping = "breaks.waitForTyping"
    case breaksTypingQuiet = "breaks.typingQuiet"
    case breaksTypingMaxWait = "breaks.typingMaxWait"
    case breaksSmartPauseCooldown = "breaks.smartPauseCooldown"
    case breaksSmartPauseMeetings = "breaks.smartPauseMeetings"
    case breaksSmartPauseFullScreen = "breaks.smartPauseFullScreen"
    case breaksMessage = "breaks.message"
    case breaksSoundStart = "breaks.soundStart"
    case breaksSoundEnd = "breaks.soundEnd"
    case breaksDoubleEscapeSkips = "breaks.doubleEscapeSkips"
    case breaksOvertimeNudge = "breaks.overtimeNudge"
    /// The break live activity: minutes to the next break in the island, or its child circle (round 7).
    case breaksLiveActivity = "breaks.liveActivity"
    // Screen break state kept across relaunches: the day (start of day, seconds since 1970) the counts belong to,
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

enum Prefs {
    static func registerDefaults() {
        let defaults: [PrefKey: Any] = [
            .expandOnHover: false, .hoverDelay: 0.1, .display: "main", .hideInFullScreen: true,
            .hideFromScreenCapture: false, .contrastOutline: false, .glassPanel: false, .longTitles: LongTitleMode.prefDefault.rawValue, .welcome: true,
            .mediaEnabled: true, .mediaPeekOnChange: true,
            .calendarEnabled: true, .calendarLeadMinutes: 5,
            .claudeEnabled: true, .codexEnabled: true, .cursorEnabled: true,
            .screenshotsToTray: true, .downloadsEnabled: true, .dropWhileDragging: true,
            .clipboardEnabled: true, .clipboardRetentionDays: 30, .clipboardIgnoredApps: "",
            .hudEnabled: false, .hudHideSystem: false,
            .powerAlerts: true, .lowBatteryThreshold: 20, .accessoriesEnabled: true,
            .timerDefaultMinutes: 25, .airPodsMaxColor: "midnight", .menuBarIcon: false, .calendarHidden: "",
            .breaksEnabled: true, .breaksInterval: 1200, .breaksShortDuration: 45, .breaksLongEnabled: true,
            .breaksLongEvery: 4, .breaksLongDuration: 180, .breaksEnforcement: BreakEnforcement.balanced.rawValue,
            .breaksSnoozesPerDay: 0, .breaksCountdownLead: 10, .breaksIdleStop: 120, .breaksWaitForTyping: true,
            .breaksAwayMinutes: 5, .breaksTypingQuiet: 2, .breaksTypingMaxWait: 60, .breaksSmartPauseCooldown: 60,
            .breaksSmartPauseMeetings: true, .breaksSmartPauseFullScreen: true,
            .breaksMessage: "Look at something far away", .breaksSoundStart: false, .breaksSoundEnd: false,
            .breaksDoubleEscapeSkips: true, .breaksOvertimeNudge: true, .breaksLiveActivity: true,
        ]
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { ($0.key.rawValue, $0.value) }))
    }

    static func bool(_ key: PrefKey) -> Bool { UserDefaults.standard.bool(forKey: key.rawValue) }
    static func double(_ key: PrefKey) -> Double { UserDefaults.standard.double(forKey: key.rawValue) }
    static func int(_ key: PrefKey) -> Int { UserDefaults.standard.integer(forKey: key.rawValue) }
    static func string(_ key: PrefKey) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? "" }
    static func set(_ value: Any?, _ key: PrefKey) { UserDefaults.standard.set(value, forKey: key.rawValue) }

    /// Decides at launch whether the tour shows, before any feature starts: an upgrade is marked done, and a fresh
    /// install holds the permissions its features would otherwise ask for at once. True when the tour should show.
    static func prepareOnboarding() -> Bool {
        let defaults = UserDefaults.standard
        let stored = Set(defaults.persistentDomain(forName: Bundle.main.bundleIdentifier ?? "com.4thstreet.island")?.keys
            .map { $0 } ?? [])
        let tour: Set<String> = [PrefKey.onboardingCompleted.rawValue, PrefKey.heldPermissions.rawValue]
        let island = Set(PrefKey.allCases.map(\.rawValue)).subtracting(tour)
        let completed = defaults.object(forKey: PrefKey.onboardingCompleted.rawValue) as? Bool
        switch OnboardingLaunch.decide(completed: completed, storedKeys: stored, islandKeys: island) {
        case .firstRun:
            set(false, .onboardingCompleted)
            set(PermissionHold.encode(PermissionHold.firstRun), .heldPermissions)
            return true
        case .resume:
            return true
        case .markDone:
            set(true, .onboardingCompleted)
            return false
        case .none:
            return false
        }
    }
}

/// Whether a feature may ask macOS for a permission on its own (`PermissionHold`).
enum PermissionGate {
    static func holds(_ permission: OnboardingPermission) -> Bool {
        PermissionHold.decode(Prefs.string(.heldPermissions)).contains(permission)
    }

    /// The Grant button: from now on the feature asks like any other time it starts.
    static func release(_ permission: OnboardingPermission) {
        guard holds(permission) else { return }
        Prefs.set(PermissionHold.releasing(permission, from: Prefs.string(.heldPermissions)), .heldPermissions)
    }
}
