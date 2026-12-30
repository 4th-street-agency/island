import AppKit
import SwiftUI
import IslandCore

/// `Island --render-menubar <folder>` draws a row of menu bar activity items (`MenuBarActivityView`) on a light menu
/// bar and a dark one, to PNGs, and exits, so their contrast can be checked without a live menu bar. The bars are flat
/// colours near what they show over a light and a dark wallpaper; the live menu bar also blends its items, so this is
/// a check of the colours chosen, not of the final pixels.
@MainActor
enum MenuBarSnapshots {
    static func render(to folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let chips = samples.compactMap { EdgeChips.menuBar(primary: nil, ranked: [$0], nativeIsland: false).first }
        for (name, scheme, bar) in [("light", ColorScheme.light, Color(hex: "#EDEAEA")!),
                                    ("dark", ColorScheme.dark, Color(hex: "#1E1E1E")!)] {
            let row = HStack(spacing: 0) {
                ForEach(chips, id: \.id) { chip in
                    MenuBarActivityView(content: MenuBarActivityContent(chip: chip))
                        .frame(width: MenuBarActivityView.width(of: chip) + 2 * MenuBarActivityView.outerInset,
                               height: MenuBarActivityView.height)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(bar)
            .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: row)
            renderer.scale = 3
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
                FileHandle.standardError.write(Data("could not render \(name)\n".utf8))
                continue
            }
            try? png.write(to: folder.appendingPathComponent("menubar-\(name).png"))
        }
        print(folder.path)
    }

    /// The break countdown Isaac reported (untinted), then the tints activities send: the urgent break, a dimmed
    /// break clock, a recording, a download, an agent waiting, the welcome sun and the white of Copied.
    private static let samples: [LiveActivity] = {
        let now = Date()
        func make(_ id: String, _ kind: ActivityKind, _ subtitle: String?, _ symbol: String?, _ tint: String?,
                  _ progress: Double? = nil) -> LiveActivity {
            LiveActivity(id: id, kind: kind, presentation: .compact, startedAt: now, subtitle: subtitle,
                         symbol: symbol, tintHex: tint, progress: progress, ongoing: true)
        }
        return [
            make("break", .screenBreak, "6m", nil, nil, 0.35),
            make("break.urgent", .screenBreak, "30s", nil, "#FF9F0A", 0.9),
            make("break.dimmed", .screenBreak, "12m", nil, "#8E8E93", 0.6),
            make("recording", .screenshot, "0:42", "record.circle", "#FF453A"),
            make("download", .download, "42%", nil, "#64D2FF", 0.42),
            make("agent", .agentWaiting, nil, "hand.raised.fill", "#FF5FA2"),
            make("welcome", .notice, nil, "sun.max.fill", "#FFD60A"),
            make("copied", .notice, nil, "doc.on.clipboard", "#FFFFFF"),
        ]
    }()
}
