import SwiftUI
import UniformTypeIdentifiers
import IslandCore

struct SettingsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        TabView {
            GeneralPane().tabItem { Label("General", systemImage: "gearshape") }
            IslandPane().tabItem { Label("Island", systemImage: "capsule") }
            ActivitiesPane(agents: model.agents, calendars: model.calendar).tabItem { Label("Activities", systemImage: "sparkles") }
            FilesPane().tabItem { Label("Files", systemImage: "tray.full") }
            SystemPane().tabItem { Label("System", systemImage: "speaker.wave.2") }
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
                Toggle("Show download progress", isOn: $downloads)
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
                // macOS does not report an AirPods Max's colour, so the spinning render follows this choice.
                Picker("AirPods Max colour", selection: $maxColor) {
                    ForEach(AccessoryVideo.maxColors, id: \.self) { color in
                        Text(color.replacingOccurrences(of: "-", with: " ").capitalized).tag(color)
                    }
                }
                .disabled(!accessories)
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
