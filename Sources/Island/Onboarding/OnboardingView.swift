import SwiftUI
import IslandCore

/// The welcome tour (shown once on first launch, and from Settings, General). Plain SwiftUI drawing throughout, in
/// Island's black and white, so it reads like the island and renders offscreen for checking.
struct OnboardingView: View {
    @ObservedObject var model: OnboardingModel
    /// False for snapshots: the mini island holds still and nothing polls.
    var live = true

    static let size = CGSize(width: 520, height: 600)

    var body: some View {
        VStack(spacing: 0) {
            Group {
                switch model.page {
                case .welcome: WelcomePage(model: model, live: live)
                case .permissions: PermissionsPage(model: model)
                case .features: FeaturesPage(model: model)
                case .places: PlacesPage()
                case .done: DonePage()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .padding(.horizontal, 32)
            // Below the transparent title bar.
            .padding(.top, 44)
            .id(model.page)
            .transition(.opacity)
            footer
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background(OnboardingStyle.background)
        // Under the transparent title bar, so the window is 520 x 600 in all.
        .ignoresSafeArea()
        .environment(\.colorScheme, .dark)
        .task(id: model.page) {
            guard live else { return }
            model.refresh()
            // Follows each grant as it happens; only this page needs it.
            while model.page == .permissions, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                model.refresh()
            }
        }
    }

    private var footer: some View {
        ZStack {
            PageDots(current: model.page.index, count: OnboardingPage.count)
            HStack {
                if model.page.showsBack {
                    Button("Back") { withAnimation(.easeOut(duration: 0.2)) { model.back() } }
                        .buttonStyle(OnboardingButtonStyle(prominent: false))
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button(model.page.primaryTitle(granted: model.grantedCount)) {
                    withAnimation(.easeOut(duration: 0.2)) { model.advance() }
                }
                .buttonStyle(OnboardingButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 22)
    }
}

enum OnboardingStyle {
    static let background = Color(red: 0.07, green: 0.07, blue: 0.08)
    static let card = Color.white.opacity(0.06)
    static let secondary = Color.white.opacity(0.6)

    static func title(_ text: String) -> some View {
        Text(text).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func lead(_ text: String) -> some View {
        Text(text).font(.system(size: 13)).foregroundStyle(secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Pages

private struct WelcomePage: View {
    @ObservedObject var model: OnboardingModel
    let live: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            MiniIsland(demo: live ? .idle : .nowPlaying, animates: live)
                .frame(maxWidth: .infinity)
            VStack(alignment: .leading, spacing: 8) {
                OnboardingStyle.title("Island lives in your menu bar")
                OnboardingStyle.lead("Hi \(model.firstName). Island turns the top of your screen into a live strip for music, meetings, timers, files and your coding agents. This short tour sets it up.")
            }
            if model.needsMove {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Move Island to Applications so it keeps your permissions", systemImage: "arrow.down.app")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                    HStack {
                        Text("Island quits and opens again from there.").font(.system(size: 12))
                            .foregroundStyle(OnboardingStyle.secondary)
                        Spacer()
                        Button(model.moving ? "Moving" : "Move to Applications") { model.moveToApplications() }
                            .buttonStyle(OnboardingButtonStyle(prominent: true, small: true))
                            .disabled(model.moving)
                    }
                    if let error = model.moveError {
                        Text(error).font(.system(size: 12)).foregroundStyle(.orange)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.14)))
            }
        }
    }
}

private struct PermissionsPage: View {
    @ObservedObject var model: OnboardingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                OnboardingStyle.title("Permissions")
                OnboardingStyle.lead("Each one is optional. Island asks macOS only when you click Grant, and you can change any of them later in System Settings, Privacy and Security.")
            }
            VStack(spacing: 0) {
                row(.calendar, symbol: "calendar", title: "Calendar", detail: "Up next and meeting countdowns.")
                Divider().overlay(Color.white.opacity(0.06))
                row(.accessibility, symbol: "keyboard", title: "Accessibility",
                    detail: "Volume and brightness keys, and Hide the macOS overlay.")
                Divider().overlay(Color.white.opacity(0.06))
                row(.bluetooth, symbol: "airpodspro", title: "Bluetooth", detail: "AirPods battery when they connect.")
                Divider().overlay(Color.white.opacity(0.06))
                row(.files, symbol: "folder", title: "Desktop and Downloads",
                    detail: "Screenshots and downloads in the tray.")
                Divider().overlay(Color.white.opacity(0.06))
                row(.screenRecording, symbol: "camera.viewfinder", title: "Screen Recording",
                    detail: "Screenshots and recordings of an area, a window or the screen.")
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OnboardingStyle.card))
        }
    }

    private func row(_ permission: OnboardingPermission, symbol: String, title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                Text(detail).font(.system(size: 12)).foregroundStyle(OnboardingStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            switch model.status(of: permission) {
            case .granted:
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(Color.islandGreen)
                    .accessibilityLabel("Granted")
            case .notAsked:
                Button("Grant") { model.grant(permission) }
                    .buttonStyle(OnboardingButtonStyle(prominent: false, small: true))
            case .denied:
                Button("Open Settings") { model.grant(permission) }
                    .buttonStyle(OnboardingButtonStyle(prominent: false, small: true))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .animation(.easeOut(duration: 0.2), value: model.status(of: permission))
    }
}

private struct FeaturesPage: View {
    @ObservedObject var model: OnboardingModel
    @AppStorage(PrefKey.breaksEnabled.rawValue) private var breaks = true
    @AppStorage(PrefKey.breaksInterval.rawValue) private var interval = 1200.0
    @AppStorage(PrefKey.breaksShortDuration.rawValue) private var shortDuration = 45.0
    @AppStorage(PrefKey.breaksLongEnabled.rawValue) private var longEnabled = true
    @AppStorage(PrefKey.breaksLongEvery.rawValue) private var longEvery = 4
    @AppStorage(PrefKey.breaksLiveActivity.rawValue) private var live = true
    @AppStorage(PrefKey.hudEnabled.rawValue) private var hud = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 8) {
                OnboardingStyle.title("Turn on what you want")
                OnboardingStyle.lead("All of it can be changed later in Settings.")
            }
            VStack(spacing: 0) {
                toggleRow("Screen breaks", isOn: $breaks, link: ("Change", { model.openSettings(.breaks) })) {
                    Text(OnboardingCopy.breaks(interval: interval, short: shortDuration, longEnabled: longEnabled,
                                               longEvery: longEvery))
                }
                divider
                toggleRow("Show the countdown in the island", isOn: $live) {
                    Text("Minutes to your next break, beside the island.")
                }
                .disabled(!breaks)
                .opacity(breaks ? 1 : 0.5)
                divider
                toggleRow("Volume and brightness in the island", isOn: $hud) {
                    Text("Shows the level in the island when you press the keys.")
                }
                divider
                toggleRow("Open Island at login", isOn: Binding(get: { model.launchAtLogin },
                                                                 set: { model.setLaunchAtLogin($0) })) {
                    Text(model.needsMove ? "Move Island to Applications first." : "Starts quietly when you log in.")
                }
                .disabled(model.needsMove)
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OnboardingStyle.card))
            VStack(spacing: 0) {
                connectRow("Claude Code", connected: model.claudeConnected, action: model.toggleClaude,
                           detail: "Approval alerts and plan limits. Edits ~/.claude/settings.json, with a backup.")
                divider
                connectRow("Cursor", connected: model.cursorConnected, action: model.toggleCursor,
                           detail: "Agent alerts. Edits ~/.cursor/hooks.json, with a backup.")
            }
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OnboardingStyle.card))
            if model.needsMove {
                Text("Connect once Island is in Applications, so the hooks point at the copy that stays.")
                    .font(.system(size: 12)).foregroundStyle(OnboardingStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let error = model.agentError {
                Text(error).font(.system(size: 12)).foregroundStyle(.orange)
            }
        }
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.06)) }

    private func toggleRow<Detail: View>(_ title: String, isOn: Binding<Bool>, link: (String, () -> Void)? = nil,
                                         @ViewBuilder detail: () -> Detail) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                detail().font(.system(size: 12)).foregroundStyle(OnboardingStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let link {
                Button(link.0, action: link.1)
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .underline()
            }
            // The island's own switch (the glance card's), drawn in SwiftUI.
            Toggle(title, isOn: isOn).toggleStyle(IslandSwitchStyle())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func connectRow(_ title: String, connected: Bool, action: @escaping () -> Void, detail: String) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    if connected {
                        Image(systemName: "checkmark.circle.fill").font(.system(size: 12)).foregroundStyle(Color.islandGreen)
                    }
                }
                Text(detail).font(.system(size: 12)).foregroundStyle(OnboardingStyle.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button(connected ? "Disconnect" : "Connect", action: action)
                .buttonStyle(OnboardingButtonStyle(prominent: false, small: true))
                .disabled(model.needsMove && !connected)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct PlacesPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            OnboardingStyle.title("Where things live")
            VStack(alignment: .leading, spacing: 14) {
                place("cursorarrow.click", "Click the island to open it. Swipe up on it, or press Escape, to close it.")
                place("gearshape", "The gear in the panel opens Settings.")
                place("magnifyingglass", "Opening Island again from Spotlight or Applications also opens Settings.")
                place(IslandSymbols.screenBreak, "The timer and breaks icons sit in the panel header, next to the gear.")
                place("power", "To quit, open Settings, General, Quit Island.")
                place("lock.shield", "A new test build may be blocked at first: open System Settings, Privacy and Security, and click Open Anyway.")
            }
            .padding(16)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OnboardingStyle.card))
            CaptureShortcutsCard()
        }
    }

    private func place(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 24)
            Text(text).font(.system(size: 13)).foregroundStyle(.white.opacity(0.85))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The capture shortcuts as they are bound now (stress test item 2: the tour never named them), one line each.
private struct CaptureShortcutsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(CaptureShortcutGuide.rows { Prefs.string(.captureShortcut(for: $0)) }, id: \.action) { row in
                HStack(spacing: 12) {
                    Text(row.keys)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .frame(minWidth: 44, alignment: .leading)
                        .fixedSize()
                    Text(row.text).font(.system(size: 12)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(OnboardingStyle.card))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Capture shortcuts")
    }
}

private struct DonePage: View {
    var body: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(Color.islandGreen)
            Text("You're set").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
            Text("Island is at the top of your screen now. Skipped something? Settings, General, Show the welcome tour again.")
                .font(.system(size: 13))
                .foregroundStyle(OnboardingStyle.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 380)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: Controls

private struct PageDots: View {
    let current: Int
    let count: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(.white.opacity(index == current ? 0.9 : 0.25))
                    .frame(width: index == current ? 16 : 6, height: 6)
            }
        }
        .animation(.easeOut(duration: 0.2), value: current)
        .accessibilityElement()
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

/// White capsule for the main action, a quiet one for the rest.
struct OnboardingButtonStyle: ButtonStyle {
    let prominent: Bool
    var small = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: small ? 12 : 13, weight: .semibold))
            .foregroundStyle(prominent ? Color.black : Color.white)
            .padding(.horizontal, small ? 12 : 18)
            .frame(height: small ? 26 : 32)
            .background(Capsule().fill(prominent ? Color.white : Color.white.opacity(0.12)))
            .opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
            .contentShape(Capsule())
    }
}
