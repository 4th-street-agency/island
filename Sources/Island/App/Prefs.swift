import Foundation
import IslandCore

enum Prefs {
    static func registerDefaults() {
        let defaults: [PrefKey: Any] = [
            .expandOnHover: false, .hoverDelay: 0.1, .display: "main", .placements: "", .edgeAnchors: "", .hideInFullScreen: true,
            .hideFromScreenCapture: false, .contrastOutline: false, .glassPanel: false, .longTitles: LongTitleMode.prefDefault.rawValue, .welcome: true,
            .mediaEnabled: true, .mediaPeekOnChange: true,
            .calendarEnabled: true, .calendarLeadMinutes: 5,
            .claudeEnabled: true, .codexEnabled: true, .cursorEnabled: true, .antigravityEnabled: true, .grokBotEnabled: true,
            .agentsDoneNotice: true,
            .screenshotsToTray: true, .downloadsEnabled: true, .dropWhileDragging: true,
            .clipboardEnabled: true, .clipboardRetentionDays: 30, .clipboardIgnoredApps: "",
            .hudEnabled: false, .hudHideSystem: false, .hudShowFocus: true,
            .powerAlerts: true, .lowBatteryThreshold: 20, .accessoriesEnabled: true,
            .timerDefaultMinutes: 25, .airPodsMaxColor: "midnight", .menuBarIcon: false, .railRings: true, .calendarHidden: "",
            .breaksEnabled: true, .breaksInterval: 1200, .breaksShortDuration: 45, .breaksLongEnabled: true,
            .breaksLongEvery: 4, .breaksLongDuration: 180, .breaksEnforcement: BreakEnforcement.balanced.rawValue,
            .breaksSnoozesPerDay: 0, .breaksCountdownLead: 10, .breaksIdleStop: 120, .breaksWaitForTyping: true,
            .breaksAwayMinutes: 5, .breaksIdlePauseMinutes: 2, .breaksTypingQuiet: 2, .breaksTypingMaxWait: 60, .breaksSmartPauseCooldown: 60,
            .breaksSmartPauseMeetings: true, .breaksSmartPauseFullScreen: false, .breaksSmartPauseCalendar: true,
            .breaksNotCallApps: NotCallApps.defaults,
            .breaksPauseMedia: true,
            .breaksMessage: "Look at something far away", .breaksSoundStart: false, .breaksSoundEnd: false,
            .captureShortcutFullscreen: CaptureShortcut.defaultFor(.fullscreen).stored,
            .captureShortcutArea: CaptureShortcut.defaultFor(.area).stored,
            .captureShortcutMenu: CaptureShortcut.defaultFor(.menu).stored,
            .captureShortcutRetake: CaptureShortcut.defaultFor(.retake).stored,
            .captureShortcutRecord: CaptureShortcut.defaultFor(.record).stored,
            .captureShortcutMarkup: CaptureShortcut.defaultFor(.markup).stored,
            .captureMarkupTool: "arrow", .captureMarkupColor: 0, .captureMarkupKeep: false,
            .captureRecordMicrophone: true, .captureRecordSystemAudio: true, .captureRecordCamera: false,
            .captureBubbleOrigin: "",
            .captureFreeze: false, .captureWindowShadow: true, .captureHideDesktopIcons: false, .captureCopy: true,
            .captureCardSeconds: 6.0, .captureSaveFolder: "", .captureLastArea: "",
            .breaksDoubleEscapeSkips: true, .breaksOvertimeNudge: true, .breaksLiveActivity: true, .breaksPointerCountdown: true,
            .featureNowPlaying: true, .featureCalendar: true, .featureAgents: true, .featureBreaks: true,
            .featureTimer: true, .featureTray: true, .featureClipboard: true, .featureCapture: true, .featureHUD: true,
            .featurePower: true, .featureTrackpad: false,
            .trackpadVolume: true, .trackpadBrightness: true, .trackpadTapPlayPause: false, .trackpadTapMute: false,
            .trackpadEdgeWidth: 0.08,
            .trackpadPressFirmness: TrackpadFirmness.prefDefault.rawValue,
            .trackpadLayoutTwo: false, .trackpadLayoutThree: false, .trackpadLayoutFour: false,
            .breaksBackground: BreakBackground.prefDefault.rawValue, .breaksArtQueue: "", .breaksArtZoom: true,
            .breaksPhotosSource: PhotoSource.prefDefault.rawValue, .breaksPhotosAlbum: "", .breaksPhotosRotation: "",
        ]
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { ($0.key.rawValue, $0.value) }))
    }

    static func bool(_ key: PrefKey) -> Bool { UserDefaults.standard.bool(forKey: key.rawValue) }
    static func double(_ key: PrefKey) -> Double { UserDefaults.standard.double(forKey: key.rawValue) }
    static func int(_ key: PrefKey) -> Int { UserDefaults.standard.integer(forKey: key.rawValue) }
    static func string(_ key: PrefKey) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? "" }
    static func set(_ value: Any?, _ key: PrefKey) { UserDefaults.standard.set(value, forKey: key.rawValue) }
    /// The Trackpad page's nine preferences, clamped into their ranges.
    static func trackpadOptions() -> TrackpadOptions {
        TrackpadOptions(volume: bool(.trackpadVolume), brightness: bool(.trackpadBrightness),
                        tapPlayPause: bool(.trackpadTapPlayPause), tapMute: bool(.trackpadTapMute),
                        edgeWidth: double(.trackpadEdgeWidth),
                        firmness: TrackpadFirmness(pref: string(.trackpadPressFirmness)),
                        layoutTwo: bool(.trackpadLayoutTwo), layoutThree: bool(.trackpadLayoutThree),
                        layoutFour: bool(.trackpadLayoutFour))
    }
    /// A feature's own control and its switch in Settings > General > Features.
    static func on(_ key: PrefKey, _ feature: FeatureSwitch) -> Bool { bool(key) && feature.isOn }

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

extension FeatureSwitch {
    /// Its switch in Settings > General > Features.
    var isOn: Bool { Prefs.bool(prefKey) }

    static var enabledNow: Set<FeatureSwitch> { enabled(Prefs.bool) }
}
