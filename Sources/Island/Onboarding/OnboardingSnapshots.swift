import AppKit
import SwiftUI
import IslandCore

/// `Island --render-onboarding <folder>` draws every tour page offscreen (ImageRenderer) to PNGs and exits, so the
/// pages can be checked without a window on screen. Nothing here reaches macOS permissions or the app's features.
@MainActor
enum OnboardingSnapshots {
    static func render(to folder: URL) {
        Prefs.registerDefaults()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let none: [OnboardingPermission: OnboardingModel.Status] = [:]
        let some: [OnboardingPermission: OnboardingModel.Status] = [.calendar: .granted, .accessibility: .notAsked,
                                                                    .bluetooth: .denied, .files: .granted]
        let pages: [(String, OnboardingModel)] = [
            ("1-welcome", OnboardingModel(preview: none, page: .welcome)),
            ("1-welcome-move", OnboardingModel(preview: none, location: .translocated, page: .welcome)),
            ("2-permissions", OnboardingModel(preview: none, page: .permissions)),
            ("2-permissions-some", OnboardingModel(preview: some, page: .permissions)),
            ("3-features", OnboardingModel(preview: none, page: .features)),
            ("3-features-move", OnboardingModel(preview: none, location: .diskImage, page: .features)),
            ("4-places", OnboardingModel(preview: none, page: .places)),
            ("5-done", OnboardingModel(preview: none, page: .done)),
        ]
        for (name, model) in pages {
            write(OnboardingView(model: model, live: false), to: folder.appendingPathComponent("\(name).png"))
        }
        for demo in MiniIsland.Demo.allCases {
            write(MiniIsland(demo: demo, animates: false).padding(12).background(OnboardingStyle.background),
                  to: folder.appendingPathComponent("mini-\(demo).png"))
        }
        // The real window, ordered in fully transparent and click-through (so nothing appears on screen), so it gets
        // its title bar and SwiftUI sizes it as it would for real: the frame must be the tour's 520 x 600.
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let window = OnboardingWindowController.makeWindow(OnboardingView(model: OnboardingModel(preview: none, page: .welcome),
                                                                          live: false))
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        print("window \(Int(window.frame.width)) x \(Int(window.frame.height)), resizable: \(window.styleMask.contains(.resizable))")
        // What the hosted view laid out inside that window (title bar chrome aside).
        if let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("window-1-welcome.png"))
        }
        window.close()
        print(folder.path)
    }

    private static func write<V: View>(_ view: V, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.cgImage else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        let rep = NSBitmapImageRep(cgImage: image)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
