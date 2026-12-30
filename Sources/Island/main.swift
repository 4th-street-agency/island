import AppKit
import ServiceManagement

if CommandLine.arguments.contains("--hook-cursor") {
    CursorHookEntry.run()
    exit(0)
}

if CommandLine.arguments.contains("--hook") {
    HookEntry.run()
    exit(0)
}

if CommandLine.arguments.contains("--statusline") {
    StatusLineEntry.run()
    exit(0)
}

// `--login-item on|off`: registers or removes the login item for the bundle this binary belongs to (on only from
// /Applications), for repairing a login item that points at the wrong copy.
if let index = CommandLine.arguments.firstIndex(of: "--login-item"), CommandLine.arguments.indices.contains(index + 1) {
    let on = CommandLine.arguments[index + 1] == "on"
    if on && !LaunchAtLogin.isAvailable { print("Login items can only be registered from /Applications."); exit(1) }
    do {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        print("Login item for \(Bundle.main.bundlePath): \(on ? "registered" : "removed") (status \(SMAppService.mainApp.status.rawValue))")
        exit(0)
    } catch {
        print("Login item: \(error.localizedDescription)")
        exit(1)
    }
}

if let index = CommandLine.arguments.firstIndex(of: "--render-onboarding") {
    let folder = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : "build/snaps/onboarding"
    MainActor.assumeIsolated { OnboardingSnapshots.render(to: URL(fileURLWithPath: folder)) }
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--render-menubar") {
    let folder = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : "build/snaps/menubar"
    MainActor.assumeIsolated { MenuBarSnapshots.render(to: URL(fileURLWithPath: folder)) }
    exit(0)
}

if let index = CommandLine.arguments.firstIndex(of: "--render-settings") {
    let folder = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : "build/snaps/settings"
    MainActor.assumeIsolated { SettingsSnapshots.render(to: URL(fileURLWithPath: folder)) }
    exit(0)
}

// Writing to a pipe whose reader died must not kill the app (the media bridge relies on this).
signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
