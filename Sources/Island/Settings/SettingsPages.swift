import SwiftUI
import UniformTypeIdentifiers
import IslandCore

// The Settings pages (spec 4.6). Every control writes its preference at once; there is no Save button. Breaks has
// its own file (BreaksSettings.swift).

// MARK: General

struct GeneralSettings: View {
    @State private var launchAtLogin = LaunchAtLogin.isOn
    @State private var needsApproval = LaunchAtLogin.status == .requiresApproval
    @AppStorage(PrefKey.display.rawValue) private var display = "main"
    @AppStorage(PrefKey.displayName.rawValue) private var displayName = ""
    @State private var screens = NSScreen.screens.map(\.displayInfo)
    @AppStorage(PrefKey.placements.rawValue) private var placements = ""
    @AppStorage(PrefKey.hideInFullScreen.rawValue) private var hideInFullScreen = true
    @AppStorage(PrefKey.railRings.rawValue) private var railRings = true
    @AppStorage(PrefKey.hideFromScreenCapture.rawValue) private var hideFromCapture = false
    @AppStorage(PrefKey.welcome.rawValue) private var welcome = true
    @AppStorage(PrefKey.menuBarIcon.rawValue) private var menuBarIcon = false

    var body: some View {
        SettingsPageView(page: .general) {
            SettingsGroup(title: "Startup") {
                ToggleRow(title: "Open Island at login", isOn: $launchAtLogin)
                    .disabled(!LaunchAtLogin.isAvailable)
                    .onChange(of: launchAtLogin) { _, wanted in
                        // Only a change from what macOS reports registers or unregisters, so resetting the
                        // toggle to the actual status below (which fires onChange again) never re-enters.
                        if wanted != LaunchAtLogin.isOn { LaunchAtLogin.set(wanted) }
                        refreshLaunchAtLogin()
                    }
                if !LaunchAtLogin.isAvailable {
                    SettingsRow(title: "Move Island to Applications",
                                caption: "Open at login works only for the copy in your Applications folder.") { EmptyView() }
                }
                if needsApproval {
                    SettingsRow(title: "Waiting for your approval",
                                caption: "Approve Island in System Settings, Login Items.") {
                        Button("Open Login Items") { LaunchAtLogin.openLoginItems() }
                    }
                }
                ToggleRow(title: "Say hello at login and unlock", isOn: $welcome)
            }
            SettingsGroup(title: "Display") {
                PickerRow(title: "Show the island on", selection: $display) {
                    ForEach(displayRows) { row in
                        Text(row.title).tag(row.tag)
                    }
                }
                // The rows follow the displays as they connect and disconnect (stress test 2026-10-30, item 14).
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
                    refreshDisplays()
                }
                .onChange(of: display) { _, _ in rememberDisplayName() }
                ForEach(placementScreens, id: \.uuid) { entry in
                    PickerRow(title: entry.screen.localizedName,
                              caption: IslandPlacement.default(isBuiltIn: entry.screen.isBuiltIn, cameraGap: entry.screen.cameraGap) == .rightEdge
                                  ? "This Mac has a Dynamic Island, so Island sits at the right edge here." : nil,
                              selection: placementBinding(for: entry.screen, uuid: entry.uuid)) {
                        // Left edge joined with dragging the rail's tab (Isaac 2026-11-11).
                        Text("Top").tag(IslandPlacement.top)
                        Text("Left edge").tag(IslandPlacement.leftEdge)
                        Text("Right edge").tag(IslandPlacement.rightEdge)
                    }
                }
                ToggleRow(title: "Show live activities on the rail",
                          caption: "Off, the rail rests as a slim tab and your live activities show only in the menu bar.",
                          isOn: $railRings)
                ToggleRow(title: "Hide in full screen apps", isOn: $hideInFullScreen)
                ToggleRow(title: "Hide from screenshots and screen sharing", isOn: $hideFromCapture)
            }
            SettingsGroup(title: "Menu bar") {
                ToggleRow(title: "Show Island in the menu bar",
                          caption: "Without the icon, open Settings from the gear in the island or on the rail, or by opening Island again from Spotlight or Applications.",
                          isOn: $menuBarIcon)
            }
            SettingsGroup(title: "Features",
                          caption: "Turning a feature off stops it and hides it from the island, the panel and Settings.") {
                ForEach(FeatureSwitch.allCases) { feature in
                    FeatureToggleRow(feature: feature)
                }
            }
            SettingsGroup {
                SettingsRow(title: "Welcome tour", caption: "A short walk through what Island does and where things live.") {
                    Button("Show the welcome tour again") {
                        NotificationCenter.default.post(name: .islandShowOnboarding, object: nil)
                    }
                }
                SettingsRow(title: "Quit Island", caption: "The island goes away until you open Island again.") {
                    Button("Quit Island") { NSApp.terminate(nil) }
                }
            }
        }
        .onAppear {
            refreshLaunchAtLogin()
            refreshDisplays()
        }
    }

    /// "Show the island on": Main, Built-in and All displays, each connected display (duplicate names numbered),
    /// and the chosen display while it is unplugged (`DisplayPickerRows`).
    private var displayRows: [DisplayPickerRow] {
        DisplayPickerRows.rows(screens: screens, stored: display, storedName: displayName)
    }

    /// The displays that get an island, each with its UUID (a screen without one gets no row). Reads `screens`
    /// so the rows follow displays connecting and disconnecting.
    private var placementScreens: [(screen: NSScreen, uuid: String)] {
        _ = screens
        return ScreenLocator.screens(for: display).compactMap { screen in screen.uuidString.map { (screen, $0) } }
    }

    /// Reads the stored choice (or the display's default) and writes through `PlacementStore.setting`; the manager
    /// re-syncs its windows on the defaults change, so the island moves at once.
    private func placementBinding(for screen: NSScreen, uuid: String) -> Binding<IslandPlacement> {
        Binding(
            get: { PlacementStore.placement(for: uuid, stored: placements, isBuiltIn: screen.isBuiltIn, cameraGap: screen.cameraGap) },
            set: { placements = PlacementStore.setting($0, for: uuid, in: placements) })
    }

    private func refreshDisplays() {
        let now = NSScreen.screens.map(\.displayInfo)
        if now != screens { screens = now }
        rememberDisplayName()
    }

    /// Keeps the chosen display's name while it is connected, so its row can still say which one once it is not.
    private func rememberDisplayName() {
        guard let id = UInt32(display), screens.contains(where: { $0.id == id }),
              let row = displayRows.first(where: { $0.tag == display }), row.title != displayName else { return }
        displayName = row.title
    }

    private func refreshLaunchAtLogin() {
        needsApproval = LaunchAtLogin.status == .requiresApproval
        if launchAtLogin != LaunchAtLogin.isOn { launchAtLogin = LaunchAtLogin.isOn }
    }
}

/// One switch in General > Features, written straight to its preference.
private struct FeatureToggleRow: View {
    let feature: FeatureSwitch
    @AppStorage private var isOn: Bool

    init(feature: FeatureSwitch) {
        self.feature = feature
        _isOn = AppStorage(wrappedValue: true, feature.prefKey.rawValue)
    }

    var body: some View {
        ToggleRow(title: feature.title, isOn: $isOn)
    }
}

// MARK: Island

struct IslandSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.expandOnHover.rawValue) private var expandOnHover = false
    @AppStorage(PrefKey.hoverDelay.rawValue) private var hoverDelay = 0.1
    @AppStorage(PrefKey.contrastOutline.rawValue) private var outline = false
    @AppStorage(PrefKey.glassPanel.rawValue) private var glass = false
    @AppStorage(PrefKey.longTitles.rawValue) private var longTitles = LongTitleMode.prefDefault.rawValue

    var body: some View {
        SettingsPageView(page: .island) {
            IslandSettingsPreview(model: model, outline: outline, glass: glass, longTitles: longTitles)
        } content: {
            SettingsGroup(title: "Opening") {
                ToggleRow(title: "Open the panel on hover, not only on click", isOn: $expandOnHover)
                SettingsRow(title: "Hover delay") {
                    HStack(spacing: 10) {
                        Slider(value: $hoverDelay, in: 0...0.5, step: 0.05).frame(width: 180).controlSize(.small)
                        Text("\(Int(hoverDelay * 1000)) ms").font(.system(size: 13).monospacedDigit())
                            .foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
                    }
                }
                .disabled(!expandOnHover)
            }
            SettingsGroup(title: "Look") {
                ToggleRow(title: "Thin outline around the island",
                          caption: "Helps the island stand out against a dark menu bar or wallpaper.", isOn: $outline)
                ToggleRow(title: "Glass panel instead of black", isOn: $glass)
            }
            SettingsGroup(title: "Notifications") {
                ToggleRow(title: "Scroll long notification titles",
                          caption: "When a title is too long for the pill, it scrolls. Turn this off to show only the icon.",
                          isOn: Binding(get: { LongTitleMode(pref: longTitles) == .scroll },
                                        set: { longTitles = ($0 ? LongTitleMode.scroll : .icon).rawValue }))
            }
        }
    }
}

// MARK: Now Playing

struct NowPlayingSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.mediaEnabled.rawValue) private var media = true
    @AppStorage(PrefKey.mediaPeekOnChange.rawValue) private var peekOnChange = true

    var body: some View {
        SettingsPageView(page: .nowPlaying) {
            NowPlayingSettingsPreview(model: model, enabled: media, peeks: peekOnChange)
        } content: {
            SettingsGroup {
                ToggleRow(title: "Show what is playing",
                          caption: "Whatever macOS says is playing, from Music to a video in a browser.", isOn: $media)
                ToggleRow(title: "Peek when the track changes", isOn: $peekOnChange)
                    .disabled(!media)
            }
        }
    }
}

// MARK: Calendar

struct CalendarSettings: View {
    let model: AppModel
    @ObservedObject var calendars: CalendarFeature
    @AppStorage(PrefKey.calendarEnabled.rawValue) private var calendar = true
    @AppStorage(PrefKey.calendarLeadMinutes.rawValue) private var lead = 5

    var body: some View {
        SettingsPageView(page: .calendar) {
            CalendarSettingsPreview(model: model, enabled: calendar, leadMinutes: lead)
        } content: {
            SettingsGroup(title: "Meeting countdown") {
                ToggleRow(title: "Count down to meetings", isOn: $calendar)
                    // Turning a feature on here is a click for its permission too, if the tour held it.
                    .onChange(of: calendar) { _, on in if on { PermissionGate.release(.calendar) } }
                StepperRow(title: "Start before a meeting", value: "\(lead) min", number: $lead, range: 1...30)
                    .disabled(!calendar)
            }
            SettingsGroup(title: "Access") {
                accessRow
            }
            if calendars.access == .granted, !calendars.calendarGroups.isEmpty {
                ForEach(calendars.calendarGroups) { group in
                    SettingsGroup(title: group.account) {
                        ForEach(group.calendars) { choice in
                            SettingsRow(title: choice.title, dot: Color(nsColor: choice.color)) {
                                Toggle(choice.title, isOn: Binding(get: { choice.shown },
                                                                   set: { calendars.setShown(choice.id, $0) }))
                                    .labelsHidden().toggleStyle(.switch).controlSize(.small)
                            }
                        }
                    }
                }
                SettingsCaption(text: "Island only reads the calendars that are on, for Up next, the Calendar tab and the meeting countdown. Calendars you add later are on until you turn them off.")
                    .padding(.horizontal, 2)
                    .padding(.top, -12)
            }
        }
    }

    @ViewBuilder
    private var accessRow: some View {
        switch calendars.access {
        case .granted:
            SettingsRow(title: "Calendar access", caption: "Island reads your calendars and never changes them.") {
                Label("Allowed", systemImage: "checkmark.circle.fill").labelStyle(.titleAndIcon)
                    .font(.system(size: 13)).foregroundStyle(.green)
            }
        case .denied:
            SettingsRow(title: "Calendar access is off",
                        caption: "Turn it on in System Settings, Privacy and Security, Calendars.") {
                Button("Open System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        case .unknown:
            SettingsRow(title: "Calendar access", caption: "Island asks macOS once, to read your next meetings.") {
                Button("Allow calendar access") { calendars.askForAccess() }
            }
        }
    }
}

// MARK: Agents

struct AgentsSettings: View {
    let model: AppModel
    @ObservedObject var agents: AgentsFeature
    @AppStorage(PrefKey.claudeEnabled.rawValue) private var claude = true
    @AppStorage(PrefKey.codexEnabled.rawValue) private var codex = true
    @AppStorage(PrefKey.cursorEnabled.rawValue) private var cursor = true
    @AppStorage(PrefKey.antigravityEnabled.rawValue) private var antigravity = true
    @AppStorage(PrefKey.grokBotEnabled.rawValue) private var grokBot = true
    @AppStorage(PrefKey.agentsDoneNotice.rawValue) private var doneNotice = true

    var body: some View {
        SettingsPageView(page: .agents) {
            AgentsSettingsPreview(model: model, enabled: claude || codex || cursor)
        } content: {
            SettingsGroup(title: "Sessions") {
                ToggleRow(title: "Claude Code sessions", isOn: $claude)
                ToggleRow(title: "Codex sessions and limits", isOn: $codex)
                ToggleRow(title: "Cursor sessions", isOn: $cursor)
                ToggleRow(title: "Antigravity limits",
                          caption: "Island runs agy usage every 15 minutes, and once a minute while Antigravity is working.",
                          isOn: $antigravity)
                ToggleRow(title: "Grok Bot weekly usage",
                          caption: "Read from what Grok Bot last saved on this Mac. Island never contacts Grok.",
                          isOn: $grokBot)
                ToggleRow(title: "Show a notice when a session finishes",
                          caption: "Only after it worked for at least a minute. Sessions that need you always show.",
                          isOn: $doneNotice)
            }
            SettingsGroup(title: "Claude Code") {
                SettingsRow(title: "Approval alerts and plan limits",
                            caption: "Connecting adds tagged hooks and a status line to ~/.claude/settings.json and keeps a backup. The status line shows your model and plan usage in Claude Code's terminal, and Island reads your 5 hour and weekly limits from it. Nothing else in the file changes, and Disconnect removes only Island's entries.") {
                    if agents.hookInstalled {
                        Button("Disconnect Claude Code") { agents.disconnectClaude() }
                    } else {
                        Button("Connect Claude Code") { agents.connectClaude() }
                    }
                }
                // Also while only the permission entry is left, so a hand edit of the file never leaves it on with no switch.
                if agents.hookInstalled || agents.permissionHookInstalled {
                    ToggleRow(title: "Answer permission prompts in Island",
                              caption: !claude
                                  ? "Turn on Claude Code sessions above to answer prompts from the island. The prompt in Claude Code still works."
                                  : agents.promptsFailed
                                  ? "Not working right now. Turn it off and on to try again. The prompt in Claude Code still works."
                                  : "When a Claude Code session asks for permission, answer it from the island. The prompt in Claude Code still works.",
                              isOn: Binding(get: { agents.permissionHookInstalled }, set: { agents.setAnswersPrompts($0) }))
                        .disabled(!claude)
                }
                if case .otherCommand(_) = agents.statusLineState {
                    SettingsRow(title: "Your own status line",
                                caption: "You already have your own status line, so Island left it alone. Claude limits show as today's token count instead.") {
                        EmptyView()
                    }
                }
            }
            SettingsGroup(title: "Cursor") {
                SettingsRow(title: "Cursor alerts",
                            caption: "Connecting adds tagged hooks to ~/.cursor/hooks.json and keeps a backup. Island only listens; it never answers Cursor's permission prompts. Disconnect removes only Island's entries.") {
                    if agents.cursorHookInstalled {
                        Button("Disconnect Cursor") { agents.disconnectCursor() }
                    } else {
                        Button("Connect Cursor") { agents.connectCursor() }
                    }
                }
            }
            if let error = agents.lastError {
                SettingsCaption(text: error, color: .orange).padding(.horizontal, 2).padding(.top, -12)
            }
        }
        .onAppear { agents.refreshHookState() }
    }
}

// MARK: Timer and keep awake

struct TimerSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.timerDefaultMinutes.rawValue) private var minutes = 25

    var body: some View {
        SettingsPageView(page: .timer) {
            TimerSettingsPreview(model: model, minutes: minutes)
        } content: {
            SettingsGroup(title: "Timer") {
                StepperRow(title: "Default length",
                           caption: "The Timer page starts at this length. Picking a length there changes it too.",
                           value: "\(minutes) min", number: $minutes, range: 1...60)
            }
            SettingsGroup(title: "Keep awake") {
                SettingsRow(title: "Keep this Mac awake",
                            caption: "Start it from the bolt in the panel header, for 15 minutes, 1 hour, 2 hours or until you stop it. The bolt fills in while it is on.") {
                    Image(systemName: IslandSymbols.keepAwake(on: false)).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: Tray and clipboard

struct TraySettings: View {
    let model: AppModel
    @AppStorage(PrefKey.screenshotsToTray.rawValue) private var screenshots = true
    @AppStorage(PrefKey.downloadsEnabled.rawValue) private var downloads = true
    @AppStorage(PrefKey.dropWhileDragging.rawValue) private var dropWhileDragging = true
    @AppStorage(PrefKey.clipboardEnabled.rawValue) private var clipboard = true
    @AppStorage(PrefKey.clipboardRetentionDays.rawValue) private var retention = 30

    var body: some View {
        SettingsPageView(page: .tray) {
            TraySettingsPreview(model: model, enabled: dropWhileDragging)
        } content: {
            SettingsGroup(title: "Tray") {
                ToggleRow(title: "Offer the tray while dragging", isOn: $dropWhileDragging)
                ToggleRow(title: "New screenshots land in the tray", isOn: $screenshots)
                    .onChange(of: screenshots) { _, on in if on { PermissionGate.release(.files) } }
                ToggleRow(title: "Show download progress", isOn: $downloads)
                    .onChange(of: downloads) { _, on in if on { PermissionGate.release(.files) } }
            }
            SettingsGroup(title: "Clipboard history") {
                ToggleRow(title: "Keep what I copy",
                          caption: "Stored encrypted on this Mac, up to \(ByteText.size(Int64(ClipboardStore.defaultMaxBytes))). When it fills up, the oldest images go first; pinned ones are kept. Very large images are kept at 2560 pixels on the long side.",
                          isOn: $clipboard)
                PickerRow(title: "Keep history for", selection: $retention) {
                    Text("1 day").tag(1)
                    Text("1 week").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                .disabled(!clipboard)
            }
            AppListEditor(key: .clipboardIgnoredApps, title: "Never keep copies from",
                          caption: "Password managers and Keychain Access are always skipped.")
                .disabled(!clipboard)
        }
    }
}

/// A list of apps kept as bundle IDs separated by commas, in its own group since the list can grow: apps whose copies
/// are never kept, and apps that never count as a call.
struct AppListEditor: View {
    let title: String
    let caption: String
    @AppStorage private var raw: String

    init(key: PrefKey, title: String, caption: String) {
        self.title = title
        self.caption = caption
        _raw = AppStorage(wrappedValue: "", key.rawValue)
    }

    private var ids: [String] { raw.split(separator: ",").map(String.init).filter { !$0.isEmpty } }

    var body: some View {
        SettingsGroup(title: title) {
            ForEach(ids, id: \.self) { id in
                SettingsRow(title: appName(id)) {
                    Button("Remove") { raw = ids.filter { $0 != id }.joined(separator: ",") }
                }
            }
            SettingsRow(title: ids.isEmpty ? "No apps yet" : "Another app", caption: caption) {
                Button("Add app...") { pickApp() }
            }
        }
    }

    private func pickApp() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url,
              let id = Bundle(url: url)?.bundleIdentifier, !ids.contains(id) else { return }
        raw = (ids + [id]).joined(separator: ",")
    }

    private func appName(_ id: String) -> String {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return id }
        return FileManager.default.displayName(atPath: url.path)
    }
}

// MARK: Volume and brightness

struct HUDSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.hudEnabled.rawValue) private var hud = false
    @AppStorage(PrefKey.hudHideSystem.rawValue) private var hideSystem = false
    @AppStorage(PrefKey.hudShowFocus.rawValue) private var showFocus = true
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        SettingsPageView(page: .hud) {
            HUDSettingsPreview(model: model, enabled: hud)
        } content: {
            SettingsGroup {
                ToggleRow(title: "Show volume and brightness in the island", isOn: $hud)
                ToggleRow(title: "Hide the macOS overlay",
                          caption: "Island takes the volume and brightness keys and sets them itself, so the macOS overlay never appears. Needs Accessibility. Turn this off and the keys work exactly as before.",
                          isOn: $hideSystem)
                    .disabled(!hud)
                    .onChange(of: hideSystem) { _, on in
                        // Turning it on is the user's intent, so this is the one place Island asks macOS to prompt.
                        if on, !AXIsProcessTrusted() {
                            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                        }
                    }
                ToggleRow(title: "Show Focus changes in the island",
                          caption: "Which Focus turned on or off. macOS still shows its own banner, which cannot be hidden. Needs Accessibility.",
                          isOn: $showFocus)
                    .disabled(!hud)
            }
            SettingsGroup(title: "Permission") {
                SettingsRow(title: "Accessibility",
                            caption: trusted ? "Allowed. Island can take the volume and brightness keys."
                                             : "Only needed to hide the macOS overlay.") {
                    if trusted {
                        Label("Allowed", systemImage: "checkmark.circle.fill").font(.system(size: 13)).foregroundStyle(.green)
                    } else {
                        Button("Grant Accessibility") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
        }
        .task {
            // Follows the grant while the page is open, so the button goes away once Accessibility is on; stops once trusted.
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
                if trusted { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

// MARK: Trackpad

struct TrackpadSettings: View {
    @AppStorage(PrefKey.trackpadVolume.rawValue) private var volume = true
    @AppStorage(PrefKey.trackpadBrightness.rawValue) private var brightness = true
    @AppStorage(PrefKey.trackpadTapPlayPause.rawValue) private var playPause = false
    @AppStorage(PrefKey.trackpadTapMute.rawValue) private var mute = false
    @AppStorage(PrefKey.trackpadEdgeWidth.rawValue) private var edgeWidth = 0.08
    @AppStorage(PrefKey.trackpadPressFirmness.rawValue) private var firmness = TrackpadFirmness.prefDefault.rawValue
    @AppStorage(PrefKey.trackpadLayoutTwo.rawValue) private var layoutTwo = false
    @AppStorage(PrefKey.trackpadLayoutThree.rawValue) private var layoutThree = false
    @AppStorage(PrefKey.trackpadLayoutFour.rawValue) private var layoutFour = false
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        SettingsPageView(page: .trackpad) {
            TrackpadDemoView(options: TrackpadOptions(
                volume: volume, brightness: brightness, tapPlayPause: playPause, tapMute: mute,
                edgeWidth: edgeWidth, firmness: TrackpadFirmness(pref: firmness)))
        } content: {
            SettingsGroup {
                ToggleRow(title: "Volume (right edge)", isOn: $volume)
                ToggleRow(title: "Brightness (left edge)", isOn: $brightness)
                ToggleRow(title: "Play/Pause (top-left tap)", isOn: $playPause)
                ToggleRow(title: "Mute (top-right tap)", isOn: $mute)
                SliderRow(title: "Edge width", value: $edgeWidth, range: TrackpadOptions.edgeWidthRange)
                SegmentedRow(title: "Press firmness", caption: "Turn off Force Click in Trackpad settings.",
                             selection: $firmness) {
                    ForEach(TrackpadFirmness.allCases, id: \.rawValue) { level in
                        Text(level.title).tag(level.rawValue)
                    }
                }
            }
            SettingsGroup {
                ToggleRow(title: "Two windows", isOn: $layoutTwo)
                ToggleRow(title: "Three windows", isOn: $layoutThree)
                ToggleRow(title: "Four windows", isOn: $layoutFour)
            }
            if !trusted {
                SettingsGroup {
                    SettingsRow(title: "Accessibility") {
                        Text("Needed").font(.system(size: 13)).foregroundStyle(.secondary)
                        Button("Grant") {
                            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                    }
                }
            }
        }
        .task {
            // Follows the grant while the page is open, so the row goes away once Accessibility is on; stops once trusted.
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
                if trusted { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

// MARK: Power and AirPods

struct PowerSettings: View {
    let model: AppModel
    @AppStorage(PrefKey.powerAlerts.rawValue) private var power = true
    @AppStorage(PrefKey.lowBatteryThreshold.rawValue) private var threshold = 20
    @AppStorage(PrefKey.accessoriesEnabled.rawValue) private var accessories = true
    @AppStorage(PrefKey.airPodsMaxColor.rawValue) private var maxColor = "midnight"

    var body: some View {
        SettingsPageView(page: .power) {
            PowerSettingsPreview(model: model, powerAlerts: power, accessories: accessories, maxColor: maxColor)
        } content: {
            SettingsGroup(title: "Power") {
                ToggleRow(title: "Plugging in, unplugging and low battery", isOn: $power)
                StepperRow(title: "Low battery at", value: "\(threshold)%", number: $threshold, range: 5...50, step: 5)
                    .disabled(!power)
            }
            SettingsGroup(title: "Headphones and accessories") {
                ToggleRow(title: "Headphones and accessories when they connect", isOn: $accessories)
                    .onChange(of: accessories) { _, on in if on { PermissionGate.release(.bluetooth) } }
                // macOS does not report an AirPods Max's colour, so the spinning render follows this choice. A build
                // without the renders shows the symbol instead, so there is nothing to choose.
                if AccessoryVideoFrames.available("airpods-max-midnight") != nil {
                    PickerRow(title: "AirPods Max colour",
                              caption: "macOS does not say which colour yours are, so Island shows this one.",
                              selection: $maxColor) {
                        ForEach(AccessoryVideo.maxColors, id: \.self) { color in
                            Text(color.replacingOccurrences(of: "-", with: " ").capitalized).tag(color)
                        }
                    }
                    .disabled(!accessories)
                }
            }
        }
    }
}

// MARK: About

struct AboutSettings: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "Development"
    }
    private var build: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "None" }

    var body: some View {
        SettingsPageView(page: .about) {
            SettingsGroup {
                SettingsRow(title: "Version") { Text(version).foregroundStyle(.secondary).textSelection(.enabled) }
                SettingsRow(title: "Build") { Text(build).foregroundStyle(.secondary).textSelection(.enabled) }
                SettingsRow(title: "Source", caption: "A private repository.") {
                    Text("4th-street-agency/island").font(.system(size: 13).monospaced()).foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            SettingsGroup {
                SettingsRow(title: "Welcome tour", caption: "What Island does, and where to find each part of it.") {
                    Button("Show the welcome tour") {
                        NotificationCenter.default.post(name: .islandShowOnboarding, object: nil)
                    }
                }
            }
            SettingsGroup(title: "Credits") {
                SettingsRow(title: "AirPods renders",
                            caption: "The spinning AirPods are Island's own renders, made in tools/airpods-renders.") {
                    EmptyView()
                }
            }
        }
    }
}
