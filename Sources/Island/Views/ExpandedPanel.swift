import SwiftUI
import IslandCore

extension PanelTab {
    var symbol: String {
        switch self {
        case .media: return "music.note"
        case .timer: return "timer"
        case .breaks: return IslandSymbols.screenBreak
        case .calendar: return "calendar"
        case .agents: return "sparkles"
        case .tray: return "tray.full"
        case .clipboard: return "doc.on.clipboard"
        }
    }

    var title: String {
        switch self {
        case .media: return "Now Playing"
        case .timer: return "Timer"
        case .breaks: return "Breaks"
        case .calendar: return "Calendar"
        case .agents: return "Agents"
        case .tray: return "Tray"
        case .clipboard: return "Clipboard"
        }
    }
}

struct ExpandedPanel: View {
    @ObservedObject var model: AppModel
    @Environment(\.islandMetrics) private var islandMetrics

    var body: some View {
        let metrics = islandMetrics ?? model.metrics
        let size = metrics.size(for: .expanded)
        VStack(spacing: 10) {
            PanelHeader(model: model)
            // Only when every feature with a page is switched off is the selected tab hidden: say so, rather than
            // open on a blank page.
            Group {
                if !model.machine.hiddenTabs.contains(model.machine.selectedTab) {
                    PanelPage(model: model, tab: model.machine.selectedTab)
                } else {
                    EmptyPanelState(symbol: "square.dashed", title: "Nothing to show",
                                    detail: "Every feature with a page is off.",
                                    action: (title: "Open Settings", run: {
                                        NotificationCenter.default.post(name: .islandOpenSettings, object: nil)
                                    }))
                }
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .id(model.machine.selectedTab)
                .transition(.islandContent(height: 24))
        }
        // The side and bottom inset match, so the cards nest concentrically in the 32 pt bottom corners.
        .padding(.horizontal, IslandMetrics.panelInset)
        // Below the notch in notch style, so the header row is never behind it.
        .padding(.top, 10 + metrics.contentTopInset(for: .expanded))
        .padding(.bottom, IslandMetrics.panelInset)
        .frame(width: size.width, height: size.height, alignment: .top)
    }
}

struct PanelHeader: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(model.visibleTabBarTabs, id: \.self) { tab in
                let selected = model.machine.selectedTab == tab
                Button {
                    withAnimation(IslandMotion.contentIn.animation) { model.send(.selectTab(tab)) }
                } label: {
                    Image(systemName: tab.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(selected ? .white : .white.opacity(0.45))
                        .frame(width: 30, height: 22)
                        .background(Capsule().fill(.white.opacity(selected ? 0.14 : 0)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(tab.title)
                .accessibilityLabel(tab.title)
            }
            Spacer()
            HeaderAccessories(model: model)
        }
    }
}

/// Keep awake, timer, capture and settings controls on the right of the panel header.
struct HeaderAccessories: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 2) {
            UtilityControls(model: model)
            // Capture had no way in from the panel (stress test 2026-10-30). The panel closes first, so the menu drops
            // from the island and the panel is never in the shot.
            if model.enabledFeatures.contains(.capture) {
                Button {
                    model.send(.escape)
                    DispatchQueue.main.async { model.capture.showMenu() }
                } label: {
                    HeaderIcon(symbol: "camera.viewfinder")
                }
                .buttonStyle(PressScaleStyle())
                // The menu's own shortcut, ⌥⇧5 unless changed in Settings; none when it is off.
                .help(CaptureShortcut(stored: Prefs.string(.captureShortcutMenu))
                    .map { "Capture and record (\($0.display))" } ?? "Capture and record")
                .accessibilityLabel("Capture and record")
            }
            HeaderBattery()
            Button {
                NotificationCenter.default.post(name: .islandOpenSettings, object: nil)
            } label: {
                HeaderIcon(symbol: "gearshape")
            }
            .buttonStyle(PressScaleStyle())
            .help("Settings")
        }
    }
}

/// Picks the page for a tab. Each feature task replaces its own case.
struct PanelPage: View {
    @ObservedObject var model: AppModel
    let tab: PanelTab

    var body: some View {
        switch tab {
        case .media:
            MediaPage(media: model.media, utilities: model.utilities, calendar: model.calendar, stats: model.stats)
        case .timer:
            TimerPage(utilities: model.utilities)
        case .breaks:
            BreaksPage(breaks: model.breaks)
        case .calendar:
            CalendarPage(calendar: model.calendar)
        case .agents:
            AgentsPage(agents: model.agents)
        case .tray:
            TrayPage(tray: model.tray, downloads: model.downloads)
        case .clipboard:
            ClipboardPage(clipboard: model.clipboard)
        }
    }
}

struct EmptyPanelState: View {
    let symbol: String
    let title: String
    let detail: String
    var action: (title: String, run: () -> Void)? = nil

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.white.opacity(0.35))
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.5))
                .multilineTextAlignment(.center)
            if let action {
                Button(action.title, action: action.run)
                    .buttonStyle(IslandButtonStyle())
                    .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct IslandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(configuration.isPressed ? 0.24 : 0.14)))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
    }
}
