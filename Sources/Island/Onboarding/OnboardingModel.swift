import AppKit
import CoreBluetooth
import EventKit
import IslandCore

/// The welcome tour's state: which page shows, each permission's live status, and the actions behind its buttons.
/// Built on the app's features; `preview` builds one with fixed statuses for the offscreen snapshots.
@MainActor
final class OnboardingModel: ObservableObject {
    enum Status: Equatable { case notAsked, granted, denied }

    @Published var page: OnboardingPage = .welcome
    @Published private(set) var status: [OnboardingPermission: Status] = [:]
    @Published private(set) var claudeConnected = false
    @Published private(set) var cursorConnected = false
    @Published private(set) var launchAtLogin = false
    @Published private(set) var moveError: String?
    @Published private(set) var moving = false

    let location: InstallLocation
    let firstName: String
    /// Opens Settings on a tab (the breaks "Change" link).
    var openSettings: (SettingsPage) -> Void = { _ in }
    var onFinish: () -> Void = {}

    private weak var app: AppModel?
    /// Accessibility has no "denied": after its first Grant the button opens System Settings instead.
    private var askedAccessibility = false
    /// macOS cannot say whether Screen Recording was refused, only whether it is allowed: after one ask, Grant opens
    /// System Settings instead, as for Accessibility.
    private var askedScreenRecording = false

    init(app: AppModel) {
        self.app = app
        location = InstallLocation.of(bundlePath: Bundle.main.bundleURL.path,
                                      home: FileManager.default.homeDirectoryForCurrentUser.path)
        firstName = OnboardingCopy.firstName(fullName: NSFullUserName(), accountName: NSUserName())
        refresh()
    }

    /// Fixed state for snapshots; nothing it does reaches macOS or the app.
    init(preview status: [OnboardingPermission: Status], location: InstallLocation = .applications, page: OnboardingPage) {
        self.location = location
        self.status = status
        self.page = page
        firstName = OnboardingCopy.firstName(fullName: NSFullUserName(), accountName: NSUserName())
    }

    var grantedCount: Int { status.values.filter { $0 == .granted }.count }

    /// Connecting Claude Code or Cursor writes this copy's path into their hooks, and launch at login registers it,
    /// so both wait until Island runs from Applications.
    var needsMove: Bool { location.shouldMove }

    func status(of permission: OnboardingPermission) -> Status { status[permission] ?? .notAsked }

    /// Polled every second while the permissions page shows; once on every other page.
    func refresh() {
        guard let app else { return }
        var next: [OnboardingPermission: Status] = [:]
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: next[.calendar] = .granted
        case .notDetermined: next[.calendar] = .notAsked
        default: next[.calendar] = .denied
        }
        next[.accessibility] = AXIsProcessTrusted() ? .granted : .notAsked
        next[.screenRecording] = CGPreflightScreenCaptureAccess() ? .granted : .notAsked
        switch CBManager.authorization {
        case .allowedAlways: next[.bluetooth] = .granted
        case .notDetermined: next[.bluetooth] = .notAsked
        default: next[.bluetooth] = .denied
        }
        let folders = [app.screenshots.folderAccess, app.downloads.folderAccess]
        next[.files] = folders.contains(false) ? .denied : folders.allSatisfy { $0 == true } ? .granted : .notAsked
        if next != status { status = next }
        if claudeConnected != app.agents.hookInstalled { claudeConnected = app.agents.hookInstalled }
        if cursorConnected != app.agents.cursorHookInstalled { cursorConnected = app.agents.cursorHookInstalled }
        if launchAtLogin != LaunchAtLogin.isOn { launchAtLogin = LaunchAtLogin.isOn }
    }

    /// A Grant button: asks macOS the same way the feature itself does, or opens System Settings once refused.
    func grant(_ permission: OnboardingPermission) {
        guard let app else { return }
        if status(of: permission) == .denied || (permission == .accessibility && askedAccessibility)
            || (permission == .screenRecording && askedScreenRecording) {
            openPrivacy(permission)
            return
        }
        switch permission {
        case .calendar: app.calendar.askForAccess()
        case .accessibility:
            askedAccessibility = true
            AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
        case .bluetooth: app.accessories.askForAccess()
        case .screenRecording:
            askedScreenRecording = true
            CGRequestScreenCaptureAccess()
        case .files:
            // Releasing the hold restarts both watchers, which open their folders off main; with a feature off, its
            // own askForAccess opens the folder once instead.
            app.screenshots.askForAccess()
            app.downloads.askForAccess()
        }
    }

    func openPrivacy(_ permission: OnboardingPermission) {
        let anchor: String
        switch permission {
        case .calendar: anchor = "Privacy_Calendars"
        case .accessibility: anchor = "Privacy_Accessibility"
        case .bluetooth: anchor = "Privacy_Bluetooth"
        case .files: anchor = "Privacy_FilesAndFolders"
        case .screenRecording: anchor = "Privacy_ScreenCapture"
        }
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }

    func toggleClaude() {
        guard let agents = app?.agents else { return }
        if agents.hookInstalled { agents.disconnectClaude() } else { agents.connectClaude() }
        refresh()
    }

    func toggleCursor() {
        guard let agents = app?.agents else { return }
        if agents.cursorHookInstalled { agents.disconnectCursor() } else { agents.connectCursor() }
        refresh()
    }

    var agentError: String? { app?.agents.lastError }

    func setLaunchAtLogin(_ on: Bool) {
        guard app != nil, on != LaunchAtLogin.isOn else { return }
        LaunchAtLogin.set(on)
        refresh()
    }

    /// The welcome page's button (the only way this happens): copies Island to Applications and opens that copy.
    func moveToApplications() {
        guard app != nil, !moving else { return }
        moving = true
        moveError = nil
        do {
            let moved = try AppMover.moveToApplications(from: Bundle.main.bundleURL, location: location)
            AppMover.relaunch(moved)
        } catch {
            moving = false
            moveError = "Couldn't move Island. Drag it to Applications in Finder, then open it from there."
        }
    }

    func advance() {
        if let next = page.next { page = next } else { finish() }
    }

    func back() {
        if let previous = page.previous { page = previous }
    }

    func finish() {
        Prefs.set(true, .onboardingCompleted)
        onFinish()
    }
}
