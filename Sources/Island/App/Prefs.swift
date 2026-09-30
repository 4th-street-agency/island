import Foundation

enum PrefKey: String {
    case expandOnHover = "island.expandOnHover"
    case hoverDelay = "island.hoverDelay"
    case display = "island.display"
    case hideInFullScreen = "island.hideInFullScreen"
    case hideFromScreenCapture = "island.hideFromScreenCapture"
    case contrastOutline = "island.contrastOutline"
    case glassPanel = "island.glassPanel"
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
}

enum Prefs {
    static func registerDefaults() {
        let defaults: [PrefKey: Any] = [
            .expandOnHover: false, .hoverDelay: 0.1, .display: "main", .hideInFullScreen: true,
            .hideFromScreenCapture: false, .contrastOutline: false, .glassPanel: false, .welcome: true,
            .mediaEnabled: true, .mediaPeekOnChange: true,
            .calendarEnabled: true, .calendarLeadMinutes: 5,
            .claudeEnabled: true, .codexEnabled: true, .cursorEnabled: true,
            .screenshotsToTray: true, .downloadsEnabled: true, .dropWhileDragging: true,
            .clipboardEnabled: true, .clipboardRetentionDays: 30, .clipboardIgnoredApps: "",
            .hudEnabled: false, .hudHideSystem: false,
            .powerAlerts: true, .lowBatteryThreshold: 20, .accessoriesEnabled: true,
            .timerDefaultMinutes: 25, .airPodsMaxColor: "midnight", .menuBarIcon: false, .calendarHidden: "",
        ]
        UserDefaults.standard.register(defaults: Dictionary(uniqueKeysWithValues: defaults.map { ($0.key.rawValue, $0.value) }))
    }

    static func bool(_ key: PrefKey) -> Bool { UserDefaults.standard.bool(forKey: key.rawValue) }
    static func double(_ key: PrefKey) -> Double { UserDefaults.standard.double(forKey: key.rawValue) }
    static func int(_ key: PrefKey) -> Int { UserDefaults.standard.integer(forKey: key.rawValue) }
    static func string(_ key: PrefKey) -> String { UserDefaults.standard.string(forKey: key.rawValue) ?? "" }
    static func set(_ value: Any?, _ key: PrefKey) { UserDefaults.standard.set(value, forKey: key.rawValue) }
}
