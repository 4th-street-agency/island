import SwiftUI
import UniformTypeIdentifiers
import IslandCore

enum SettingsTab: String {
    case general, island, activities, breaks, files, system
}

/// Which Settings tab shows, so other windows (the tour's "Change" link) can open a specific one.
final class SettingsSelection: ObservableObject {
    @Published var tab: SettingsTab = .general
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var selection: SettingsSelection

    var body: some View {
        TabView(selection: $selection.tab) {
            GeneralPane().tabItem { Label("General", systemImage: "gearshape") }.tag(SettingsTab.general)
            IslandPane().tabItem { Label("Island", systemImage: "capsule") }.tag(SettingsTab.island)
            ActivitiesPane(agents: model.agents, calendars: model.calendar).tabItem { Label("Activities", systemImage: "sparkles") }
                .tag(SettingsTab.activities)
            BreaksPane().tabItem { Label("Breaks", systemImage: IslandSymbols.screenBreak) }.tag(SettingsTab.breaks)
            FilesPane().tabItem { Label("Files", systemImage: "tray.full") }.tag(SettingsTab.files)
            SystemPane().tabItem { Label("System", systemImage: "speaker.wave.2") }.tag(SettingsTab.system)
        }
        .frame(width: 580, height: 480)
    }
}

struct GeneralPane: View {
    @State private var launchAtLogin = LaunchAtLogin.isOn
    @State private var needsApproval = LaunchAtLogin.status == .requiresApproval
    @AppStorage(PrefKey.display.rawValue) private var display = "main"
    @AppStorage(PrefKey.hideInFullScreen.rawValue) private var hideInFullScreen = true
    @AppStorage(PrefKey.hideFromScreenCapture.rawValue) private var hideFromCapture = false
    @AppStorage(PrefKey.welcome.rawValue) private var welcome = true
    @AppStorage(PrefKey.menuBarIcon.rawValue) private var menuBarIcon = false

    var body: some View {
        Form {
            Toggle("Open Island at login", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { _, wanted in
                    // Only a change from what macOS reports registers or unregisters, so resetting the
                    // toggle to the actual status below (which fires onChange again) never re-enters.
                    if wanted != LaunchAtLogin.isOn { LaunchAtLogin.set(wanted) }
                    refreshLaunchAtLogin()
                }
            if needsApproval {
                HStack {
                    Text("Approve Island in System Settings, Login Items.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Login Items") { LaunchAtLogin.openLoginItems() }
                }
            }
            Picker("Show the island on", selection: $display) {
                Text("Main display").tag("main")
                Text("Built-in display").tag("builtin")
                ForEach(NSScreen.screens, id: \.displayID) { screen in
                    Text(screen.localizedName).tag(String(screen.displayID))
                }
            }
            Toggle("Hide in full screen apps", isOn: $hideInFullScreen)
            Toggle("Hide from screenshots and screen sharing", isOn: $hideFromCapture)
            Toggle("Say hello at login and unlock", isOn: $welcome)
            Section {
                Toggle("Show Island in the menu bar", isOn: $menuBarIcon)
                Text("Without the icon, open Settings from the gear in the island, or by opening Island again from Spotlight or Applications.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Button("Show the welcome tour again") {
                        NotificationCenter.default.post(name: .islandShowOnboarding, object: nil)
                    }
                    Spacer()
                    Button("Quit Island") { NSApp.terminate(nil) }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshLaunchAtLogin() }
    }

    private func refreshLaunchAtLogin() {
        needsApproval = LaunchAtLogin.status == .requiresApproval
        if launchAtLogin != LaunchAtLogin.isOn { launchAtLogin = LaunchAtLogin.isOn }
    }
}

struct IslandPane: View {
    @AppStorage(PrefKey.expandOnHover.rawValue) private var expandOnHover = false
    @AppStorage(PrefKey.hoverDelay.rawValue) private var hoverDelay = 0.1
    @AppStorage(PrefKey.contrastOutline.rawValue) private var outline = false
    @AppStorage(PrefKey.glassPanel.rawValue) private var glass = false
    @AppStorage(PrefKey.longTitles.rawValue) private var longTitles = LongTitleMode.prefDefault.rawValue

    var body: some View {
        Form {
            Toggle("Open the panel on hover, not only on click", isOn: $expandOnHover)
            LabeledContent("Hover delay") {
                HStack {
                    Slider(value: $hoverDelay, in: 0...0.5, step: 0.05)
                    Text("\(Int(hoverDelay * 1000)) ms").monospacedDigit().frame(width: 60, alignment: .trailing)
                }
            }
            Toggle("Thin outline around the island", isOn: $outline)
            Toggle("Glass panel instead of black", isOn: $glass)
            Picker("Long notification titles", selection: $longTitles) {
                Text("Scroll").tag(LongTitleMode.scroll.rawValue)
                Text("Icon only").tag(LongTitleMode.icon.rawValue)
            }
            Text("When a title is too long for the pill.").font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
    }
}

struct ActivitiesPane: View {
    @ObservedObject var agents: AgentsFeature
    @ObservedObject var calendars: CalendarFeature
    @AppStorage(PrefKey.mediaEnabled.rawValue) private var media = true
    @AppStorage(PrefKey.mediaPeekOnChange.rawValue) private var peekOnChange = true
    @AppStorage(PrefKey.calendarEnabled.rawValue) private var calendar = true
    @AppStorage(PrefKey.calendarLeadMinutes.rawValue) private var lead = 5
    @AppStorage(PrefKey.claudeEnabled.rawValue) private var claude = true
    @AppStorage(PrefKey.codexEnabled.rawValue) private var codex = true
    @AppStorage(PrefKey.cursorEnabled.rawValue) private var cursor = true

    var body: some View {
        Form {
            Section("Now Playing") {
                Toggle("Show what is playing", isOn: $media)
                Toggle("Peek when the track changes", isOn: $peekOnChange)
            }
            Section("Calendar") {
                Toggle("Count down to meetings", isOn: $calendar)
                    // Turning a feature on here is a click for its permission too, if the tour held it.
                    .onChange(of: calendar) { _, on in if on { PermissionGate.release(.calendar) } }
                Stepper("Start \(lead) minutes before", value: $lead, in: 1...30)
            }
            if calendars.access == .granted, !calendars.calendarGroups.isEmpty {
                ForEach(calendars.calendarGroups) { group in
                    Section(group.account) {
                        ForEach(group.calendars) { choice in
                            Toggle(isOn: Binding(get: { choice.shown }, set: { calendars.setShown(choice.id, $0) })) {
                                HStack(spacing: 8) {
                                    Circle().fill(Color(nsColor: choice.color)).frame(width: 9, height: 9)
                                    Text(choice.title)
                                }
                            }
                        }
                    }
                }
                Text("Island only reads the calendars that are on, for Up next, the Calendar tab and the meeting countdown. Calendars you add later are on until you turn them off.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Coding agents") {
                Toggle("Claude Code sessions", isOn: $claude)
                Toggle("Codex sessions and limits", isOn: $codex)
                Toggle("Cursor sessions", isOn: $cursor)
                LabeledContent("Approval alerts and plan limits") {
                    if agents.hookInstalled {
                        Button("Disconnect Claude Code") { agents.disconnectClaude() }
                    } else {
                        Button("Connect Claude Code") { agents.connectClaude() }
                    }
                }
                Text("Connecting adds tagged hooks and a status line to ~/.claude/settings.json and keeps a backup. The status line shows your model and plan usage in Claude Code's terminal, and Island reads your 5 hour and weekly limits from it. Nothing else in the file changes, and Disconnect removes only Island's entries.")
                    .font(.caption).foregroundStyle(.secondary)
                if case .otherCommand(_) = agents.statusLineState {
                    Text("You already have your own status line, so Island left it alone. Claude limits show as today's token count instead.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Cursor alerts") {
                    if agents.cursorHookInstalled {
                        Button("Disconnect Cursor") { agents.disconnectCursor() }
                    } else {
                        Button("Connect Cursor") { agents.connectCursor() }
                    }
                }
                Text("Connecting adds tagged hooks to ~/.cursor/hooks.json and keeps a backup. Island only listens; it never answers Cursor's permission prompts. Disconnect removes only Island's entries.")
                    .font(.caption).foregroundStyle(.secondary)
                if let error = agents.lastError {
                    Text(error).font(.caption).foregroundStyle(.orange)
                }
            }
        }
        .formStyle(.grouped)
        .onAppear { agents.refreshHookState() }
    }
}

/// Screen breaks (spec 5.1). Lengths are stored in seconds; the pane shows minutes where that reads better.
struct BreaksPane: View {
    @AppStorage(PrefKey.breaksEnabled.rawValue) private var enabled = true
    @AppStorage(PrefKey.breaksInterval.rawValue) private var interval = 1200.0
    @AppStorage(PrefKey.breaksShortDuration.rawValue) private var shortDuration = 45.0
    @AppStorage(PrefKey.breaksLongEnabled.rawValue) private var longEnabled = true
    @AppStorage(PrefKey.breaksLongEvery.rawValue) private var longEvery = 4
    @AppStorage(PrefKey.breaksLongDuration.rawValue) private var longDuration = 180.0
    @AppStorage(PrefKey.breaksEnforcement.rawValue) private var enforcement = BreakEnforcement.balanced.rawValue
    @AppStorage(PrefKey.breaksSnoozesPerDay.rawValue) private var snoozes = 0
    @AppStorage(PrefKey.breaksDoubleEscapeSkips.rawValue) private var doubleEscape = true
    @AppStorage(PrefKey.breaksWaitForTyping.rawValue) private var waitForTyping = true
    @AppStorage(PrefKey.breaksSmartPauseMeetings.rawValue) private var meetings = true
    @AppStorage(PrefKey.breaksSmartPauseFullScreen.rawValue) private var fullScreen = true
    @AppStorage(PrefKey.breaksCountdownLead.rawValue) private var lead = 10.0
    @AppStorage(PrefKey.breaksOvertimeNudge.rawValue) private var overtime = true
    @AppStorage(PrefKey.breaksLiveActivity.rawValue) private var live = true
    @AppStorage(PrefKey.breaksAwayMinutes.rawValue) private var awayMinutes = 5
    @AppStorage(PrefKey.breaksSoundStart.rawValue) private var soundStart = false
    @AppStorage(PrefKey.breaksSoundEnd.rawValue) private var soundEnd = false
    @AppStorage(PrefKey.breaksMessage.rawValue) private var message = "Look at something far away"

    var body: some View {
        Form {
            Section {
                Toggle("Screen breaks", isOn: $enabled)
            }
            Group {
                Section("Schedule") {
                    Stepper("Show breaks after \(BreakText.duration(interval))", value: minutes($interval), in: 5...90)
                    Stepper("Break duration \(BreakText.duration(shortDuration))", value: $shortDuration, in: 15...300, step: 15)
                }
                Section("Long breaks") {
                    Toggle("Take a long break now and then", isOn: $longEnabled)
                    Stepper("Every \(ordinal(longEvery)) break", value: $longEvery, in: 2...10)
                        .disabled(!longEnabled)
                    Stepper("Long break duration \(BreakText.duration(longDuration))", value: minutes($longDuration), in: 1...15)
                        .disabled(!longEnabled)
                }
                Section("Enforcement") {
                    Picker("How hard to skip", selection: $enforcement) {
                        Text("Casual").tag(BreakEnforcement.casual.rawValue)
                        Text("Balanced").tag(BreakEnforcement.balanced.rawValue)
                        Text("Hardcore").tag(BreakEnforcement.hardcore.rawValue)
                    }
                    .pickerStyle(.segmented)
                    Text(enforcementHelp).font(.caption).foregroundStyle(.secondary)
                    Picker("Snoozes per day", selection: $snoozes) {
                        ForEach([1, 2, 3, 5, 10], id: \.self) { Text("\($0)").tag($0) }
                        Text("Unlimited").tag(0)
                    }
                    Toggle("Press Escape twice to skip", isOn: $doubleEscape)
                }
                Section("Smart pause") {
                    Toggle("Wait for me to finish typing or dragging", isOn: $waitForTyping)
                    Toggle("Pause during meetings and calls", isOn: $meetings)
                    Toggle("Pause while a full screen app is in front", isOn: $fullScreen)
                }
                Section("Time away") {
                    Picker("Count time away as a break after", selection: $awayMinutes) {
                        ForEach([2, 3, 5, 10], id: \.self) { Text("\($0) minutes").tag($0) }
                    }
                    Text("Reading or watching with no input never resets the countdown; being away this long does, or counts as a break once half the interval has passed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Section("Before and after a break") {
                    Toggle("Show the countdown in the island", isOn: $live)
                    Picker("Countdown before a break", selection: $lead) {
                        Text("Off").tag(0.0)
                        ForEach([5.0, 10.0, 15.0], id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                    }
                    Toggle("Nudge me after breaks in a row are skipped", isOn: $overtime)
                    Toggle("Play a sound when a break starts", isOn: $soundStart)
                    Toggle("Play a sound when a break ends", isOn: $soundEnd)
                }
                Section("Break message") {
                    TextField("Message", text: $message, prompt: Text("Look at something far away"))
                    Text("Shown on the break screen. Long breaks always ask you to stand up and stretch.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .disabled(!enabled)
        }
        .formStyle(.grouped)
    }

    /// Seconds stored, minutes shown.
    private func minutes(_ seconds: Binding<Double>) -> Binding<Int> {
        Binding(get: { Int((seconds.wrappedValue / 60).rounded()) }, set: { seconds.wrappedValue = Double($0) * 60 })
    }

    private func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : ["th", "st", "nd", "rd", "th", "th", "th", "th", "th", "th"][n % 10]
        return "\(n)\(suffix)"
    }

    private var enforcementHelp: String {
        switch BreakEnforcement(rawValue: enforcement) ?? .balanced {
        case .casual: return "Skip is there from the start."
        case .balanced: return "Skip appears after 5 seconds."
        case .hardcore: return "No Skip button. Snoozes still work until they run out."
        }
    }
}

struct FilesPane: View {
    @AppStorage(PrefKey.screenshotsToTray.rawValue) private var screenshots = true
    @AppStorage(PrefKey.downloadsEnabled.rawValue) private var downloads = true
    @AppStorage(PrefKey.dropWhileDragging.rawValue) private var dropWhileDragging = true
    @AppStorage(PrefKey.clipboardEnabled.rawValue) private var clipboard = true
    @AppStorage(PrefKey.clipboardRetentionDays.rawValue) private var retention = 30

    var body: some View {
        Form {
            Section("Tray") {
                Toggle("Offer the tray while dragging", isOn: $dropWhileDragging)
                Toggle("New screenshots land in the tray", isOn: $screenshots)
                    .onChange(of: screenshots) { _, on in if on { PermissionGate.release(.files) } }
                Toggle("Show download progress", isOn: $downloads)
                    .onChange(of: downloads) { _, on in if on { PermissionGate.release(.files) } }
            }
            Section("Clipboard history") {
                Toggle("Keep what I copy", isOn: $clipboard)
                Picker("Keep history for", selection: $retention) {
                    Text("1 day").tag(1)
                    Text("1 week").tag(7)
                    Text("30 days").tag(30)
                    Text("90 days").tag(90)
                    Text("1 year").tag(365)
                }
                IgnoredAppsEditor()
            }
        }
        .formStyle(.grouped)
    }
}

struct IgnoredAppsEditor: View {
    @AppStorage(PrefKey.clipboardIgnoredApps.rawValue) private var raw = ""

    private var ids: [String] { raw.split(separator: ",").map(String.init).filter { !$0.isEmpty } }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Never keep copies from").font(.callout)
            ForEach(ids, id: \.self) { id in
                HStack {
                    Text(appName(id))
                    Spacer()
                    Button("Remove") { raw = ids.filter { $0 != id }.joined(separator: ",") }
                }
            }
            Button("Add app...") { pickApp() }
            Text("Password managers and Keychain Access are always skipped.")
                .font(.caption).foregroundStyle(.secondary)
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

struct SystemPane: View {
    @AppStorage(PrefKey.hudEnabled.rawValue) private var hud = false
    @AppStorage(PrefKey.hudHideSystem.rawValue) private var hideSystem = false
    @AppStorage(PrefKey.powerAlerts.rawValue) private var power = true
    @AppStorage(PrefKey.lowBatteryThreshold.rawValue) private var threshold = 20
    @AppStorage(PrefKey.accessoriesEnabled.rawValue) private var accessories = true
    @AppStorage(PrefKey.airPodsMaxColor.rawValue) private var maxColor = "midnight"
    @State private var trusted = AXIsProcessTrusted()

    var body: some View {
        Form {
            Section("Volume and brightness") {
                Toggle("Show volume and brightness in the island", isOn: $hud)
                Toggle("Hide the macOS overlay", isOn: $hideSystem).disabled(!hud)
                    .onChange(of: hideSystem) { _, on in
                        // Turning it on is the user's intent, so this is the one place Island asks macOS to prompt.
                        if on, !AXIsProcessTrusted() {
                            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
                        }
                    }
                Text("Island takes the volume and brightness keys and sets them itself, so the macOS overlay never appears. Needs Accessibility. Turn this off and the keys work exactly as before.")
                    .font(.caption).foregroundStyle(.secondary)
                if hud, hideSystem, !trusted {
                    Button("Grant Accessibility") {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            Section("Power and accessories") {
                Toggle("Plugging in, unplugging and low battery", isOn: $power)
                Stepper("Low battery at \(threshold)%", value: $threshold, in: 5...50, step: 5)
                Toggle("Headphones and accessories when they connect", isOn: $accessories)
                    .onChange(of: accessories) { _, on in if on { PermissionGate.release(.bluetooth) } }
                // macOS does not report an AirPods Max's colour, so the spinning render follows this choice. Builds
                // without the renders (shared ones) show the symbol instead, so there is nothing to choose.
                if AccessoryVideoFrames.available("airpods-max-midnight") != nil {
                    Picker("AirPods Max colour", selection: $maxColor) {
                        ForEach(AccessoryVideo.maxColors, id: \.self) { color in
                            Text(color.replacingOccurrences(of: "-", with: " ").capitalized).tag(color)
                        }
                    }
                    .disabled(!accessories)
                }
            }
        }
        .formStyle(.grouped)
        .task {
            // Follows the grant while the pane is open, so the button goes away once Accessibility is on; stops once trusted.
            while !Task.isCancelled {
                trusted = AXIsProcessTrusted()
                if trusted { break }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}
