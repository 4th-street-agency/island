import SwiftUI
import IslandCore

/// Which Settings page shows, so other windows (the tour's "Change" link) can open a specific one, and whether the
/// window is on screen, so the previews animate only then.
final class SettingsNavigation: ObservableObject {
    @Published var page: SettingsPage = .general
    /// False while the window is closed, minimized or fully covered.
    @Published var isVisible = false
}

/// The Settings window (redesign 2026-10-01, spec 4.6): a System Settings style sidebar of pages, each a roomy
/// scrolling page with a header, a live preview where it helps, and grouped rows.
struct SettingsView: View {
    /// Not observed: the island republishes it as activities come and go, which would redraw every page. The
    /// previews only need its metrics, kept below.
    let model: AppModel
    @ObservedObject var navigation: SettingsNavigation
    @State private var metrics = IslandMetrics(menuBarHeight: 30)
    /// The sidebar leaves out the pages of features switched off in General (`FeatureSwitch`).
    @State private var pages = FeatureSwitch.visiblePages(enabled: FeatureSwitch.enabledNow)

    var body: some View {
        NavigationSplitView {
            List(pages, selection: selection) { page in
                HStack(spacing: 8) {
                    SettingsIcon(page: page, size: 22)
                    Text(page.title).lineLimit(1)
                }
                .padding(.vertical, 1)
                .tag(page)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: SettingsLayout.sidebarWidth, ideal: SettingsLayout.sidebarWidth,
                                            max: SettingsLayout.sidebarWidth)
        } detail: {
            SettingsDetail(page: navigation.page, model: model)
                .id(navigation.page)
                .environment(\.settingsAnimates, navigation.isVisible)
        }
        // On the split view, not the sidebar column: there it resets the column to its default width.
        .toolbar(removing: .sidebarToggle)
        .environment(\.settingsMetrics, metrics)
        .onReceive(model.$metrics) { metrics = $0 }
        .onReceive(NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)) { _ in
            let next = FeatureSwitch.visiblePages(enabled: FeatureSwitch.enabledNow)
            if next != pages { pages = next }
        }
        .frame(minWidth: SettingsLayout.minWindow.width, idealWidth: SettingsLayout.window.width,
               minHeight: SettingsLayout.minWindow.height, idealHeight: SettingsLayout.window.height)
    }

    /// The list wants an optional selection; there is always a page.
    private var selection: Binding<SettingsPage?> {
        Binding(get: { navigation.page }, set: { if let page = $0 { navigation.page = page } })
    }
}

/// One page's content.
struct SettingsDetail: View {
    let page: SettingsPage
    let model: AppModel

    var body: some View {
        switch page {
        case .general: GeneralSettings()
        case .island: IslandSettings(model: model)
        case .nowPlaying: NowPlayingSettings(model: model)
        case .calendar: CalendarSettings(model: model, calendars: model.calendar)
        case .agents: AgentsSettings(model: model, agents: model.agents)
        case .breaks: BreaksSettings(model: model)
        case .timer: TimerSettings(model: model)
        case .tray: TraySettings(model: model)
        case .capture: CaptureSettings(model: model)
        case .hud: HUDSettings(model: model)
        case .trackpad: TrackpadSettings()
        case .power: PowerSettings(model: model)
        case .about: AboutSettings()
        }
    }
}
