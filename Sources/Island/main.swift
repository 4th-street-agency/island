import AppKit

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

if let index = CommandLine.arguments.firstIndex(of: "--render-onboarding") {
    let folder = CommandLine.arguments.indices.contains(index + 1) ? CommandLine.arguments[index + 1] : "build/snaps/onboarding"
    MainActor.assumeIsolated { OnboardingSnapshots.render(to: URL(fileURLWithPath: folder)) }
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
