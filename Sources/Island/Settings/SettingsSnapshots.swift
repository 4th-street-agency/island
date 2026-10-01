import AppKit
import SwiftUI
import IslandCore

/// `Island --render-settings <folder>` draws every Settings page, light and dark, to PNGs and exits, so the pages can
/// be checked without a window on screen. Each page is the real window, ordered in fully transparent and
/// click-through at 780 x 580 (ImageRenderer cannot draw AppKit backed controls such as switches and pop ups, so the
/// window's own view is cached instead). The model is built but never started: nothing reaches macOS permissions,
/// the features or the live island, and no preference is written.
@MainActor
enum SettingsSnapshots {
    static func render(to folder: URL) {
        Prefs.registerDefaults()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let model = AppModel()
        model.calendar.showPreview(demoCalendars)
        // The AirPods spin decodes off the main thread; wait for it so the Power preview shows the render.
        if let video = AccessoryVideoFrames.video(productID: "0x201F", name: "AirPods Max",
                                                  maxColor: Prefs.string(.airPodsMaxColor)) {
            AccessoryVideoFrames.shared.load(video, pixelHeight: AccessoryVideoFrames.pixelHeight(for: model.metrics.capsuleHeight))
            let deadline = Date().addingTimeInterval(10)
            while AccessoryVideoFrames.shared.loaded?.name != video, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        let floating = model.metrics
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for page in SettingsPage.allCases {
                write(page, model: model, appearance: appearance,
                      to: folder.appendingPathComponent("\(page.rawValue)-\(name).png"))
            }
        }
        // Whole pages, light, in a window tall enough to show every group without scrolling.
        for page in SettingsPage.allCases {
            write(page, model: model, appearance: .aqua, height: 1900,
                  to: folder.appendingPathComponent("\(page.rawValue)-full.png"))
        }
        // The previews follow the island's own metrics: on a notched screen they take the notch's flush form.
        model.updateMetrics(IslandMetrics(menuBarHeight: 32, notch: AppModel.simulatedNotch))
        for page in [SettingsPage.island, .nowPlaying, .breaks, .power] {
            write(page, model: model, appearance: .darkAqua,
                  to: folder.appendingPathComponent("\(page.rawValue)-notch.png"))
        }
        model.updateMetrics(floating)
        print(folder.path)
    }

    private static func write(_ page: SettingsPage, model: AppModel, appearance: NSAppearance.Name,
                              height: CGFloat? = nil, to url: URL) {
        // The whole app takes the appearance too: some views resolve their background against it, not the window's.
        NSApp.appearance = NSAppearance(named: appearance)
        let navigation = SettingsNavigation()
        navigation.page = page
        let view = SettingsView(model: model, navigation: navigation)
        let window: NSWindow
        if let height {
            // Borderless, so macOS does not shrink it to fit the screen.
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsLayout.window.width, height: height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = NSHostingView(rootView: view)
            window.isReleasedWhenClosed = false
        } else {
            window = SettingsWindowController.makeWindow(view)
        }
        window.appearance = NSAppearance(named: appearance)
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        defer { window.close() }
        guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        // Views that draw themselves (not their layers) resolve colours against the current drawing appearance.
        window.effectiveAppearance.performAsCurrentDrawingAppearance { view.cacheDisplay(in: view.bounds, to: rep) }
        try? onWindowBackground(rep, appearance: appearance).representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The window's frame view paints its background, not the content view, so the cached page is laid over the
    /// window background colour of its appearance, as it shows on screen.
    private static func onWindowBackground(_ rep: NSBitmapImageRep, appearance: NSAppearance.Name) -> NSBitmapImageRep {
        guard let flat = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: rep.pixelsWide, pixelsHigh: rep.pixelsHigh,
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return rep }
        // Points, like the cached rep, before the context is made from it.
        flat.size = rep.size
        guard let context = NSGraphicsContext(bitmapImageRep: flat) else { return rep }
        var background = NSColor.windowBackgroundColor
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            background = NSColor.windowBackgroundColor.usingColorSpace(.deviceRGB) ?? .windowBackgroundColor
        }
        let bounds = NSRect(origin: .zero, size: rep.size)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        background.setFill()
        bounds.fill()
        rep.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return flat
    }

    private static let demoCalendars: [CalendarFeature.CalendarGroup] = [
        .init(id: "icloud", account: "iCloud", calendars: [
            .init(id: "home", title: "Home", color: .systemBlue, shown: true),
            .init(id: "family", title: "Family", color: .systemGreen, shown: true),
            .init(id: "birthdays", title: "Birthdays", color: .systemPurple, shown: false),
        ]),
        .init(id: "work", account: "Work", calendars: [
            .init(id: "calendar", title: "Calendar", color: .systemOrange, shown: true),
            .init(id: "holidays", title: "Holidays", color: .systemRed, shown: false),
        ]),
    ]
}
