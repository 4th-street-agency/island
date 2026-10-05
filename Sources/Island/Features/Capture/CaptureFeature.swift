import AppKit
import IslandCore

/// Island Capture (spec 2026-10-05): takes a screenshot, writes it into the tray, copies it, and shows it in the
/// island. Shortcuts, the overlay, the card and pins arrive in later tasks.
@MainActor
final class CaptureFeature: ObservableObject, IslandFeature {
    static let cardID = "capture.card"
    static let timerID = "capture.timer"
    static let permissionID = "capture.permission"
    static let tintHex = "#64D2FF"

    var options = CaptureOptions()
    /// Set by `AppModel`: shortcuts do nothing while the break screen is up.
    var isOnBreak: () -> Bool = { false }

    let hub: ActivityHub
    let tray: TrayFeature
    private var busy = false

    init(hub: ActivityHub, tray: TrayFeature) {
        self.hub = hub
        self.tray = tray
    }

    func syncWithPrefs() {}

    // MARK: Capturing

    func captureFullscreen() {
        guard ready() else { return }
        let point = Self.pointer()
        guard let display = CaptureGeometry.display(containing: point, in: CaptureEngine.displays()) else { return }
        run(.fullscreen) { [options] in
            try await CaptureEngine.capture(display: display, rect: nil, hideDesktopIcons: options.hideDesktopIcons)
        }
    }

    /// `rect` in CoreGraphics global points on `display`.
    func capture(rect: CGRect, on display: CaptureDisplay, mode: CaptureMode = .area) {
        guard ready() else { return }
        run(mode) { [options] in
            try await CaptureEngine.capture(display: display, rect: rect, hideDesktopIcons: options.hideDesktopIcons)
        }
    }

    func capture(windowID: CGWindowID, app: String) {
        guard ready() else { return }
        run(.window(app: app)) { [options] in
            try await CaptureEngine.capture(windowID: windowID, shadow: options.windowShadow)
        }
    }

    /// The "Allow Screen Recording" peek's click, and the Capture page's Grant button once asked.
    func openPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    /// The pointer in CoreGraphics global points.
    static func pointer() -> CGPoint {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? 0
        return CaptureGeometry.cgPoint(fromAppKit: NSEvent.mouseLocation, primaryHeight: primaryHeight)
    }

    // MARK: Private

    private func ready() -> Bool {
        guard !isOnBreak(), !busy else { return false }
        guard CaptureEngine.hasPermission else {
            // The first time this puts Island in the Screen Recording list; after that it is the peek alone.
            CGRequestScreenCaptureAccess()
            peek(id: Self.permissionID, title: "Allow Screen Recording", symbol: "lock.fill", seconds: 5)
            return false
        }
        return true
    }

    private func run(_ mode: CaptureMode, _ body: @escaping @MainActor () async throws -> CaptureEngine.Shot) {
        busy = true
        Task { @MainActor in
            defer { busy = false }
            do {
                finish(try await body(), mode: mode)
            } catch {
                NSLog("Island capture failed: %{public}@", String(describing: error))
                peek(id: "capture.failed", title: "Capture failed", symbol: "exclamationmark.triangle.fill", seconds: 3)
            }
        }
    }

    private func finish(_ shot: CaptureEngine.Shot, mode: CaptureMode) {
        guard let png = CaptureEngine.png(shot),
              let item = tray.addCapture(png, name: CaptureNaming.trayName(at: Date())) else {
            peek(id: "capture.failed", title: "Capture failed", symbol: "exclamationmark.triangle.fill", seconds: 3)
            return
        }
        var copied = false
        if options.copyAfterCapture {
            Self.copyToPasteboard(png)
            copied = true
        }
        show(item: item, shot: shot, mode: mode, copied: copied)
    }

    /// Task 6 stand-in for the card (Task 7 replaces this method): a peek with the size.
    private func show(item: TrayItem, shot: CaptureEngine.Shot, mode: CaptureMode, copied: Bool) {
        peek(id: Self.cardID, title: mode.title,
             subtitle: CaptureText.detail(size: shot.pointSize, copied: copied, saved: false),
             symbol: "camera.viewfinder", seconds: 3)
    }

    /// PNG and TIFF only, never a file URL, so clipboard history keeps it as an image (Review Focus 4). Written as an
    /// ordinary copy, not through `ClipboardFeature`'s own-write path, so history records it.
    static func copyToPasteboard(_ png: Data) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    func peek(id: String, title: String, subtitle: String? = nil, symbol: String, seconds: TimeInterval) {
        let now = Date()
        hub.send(.upsert(LiveActivity(id: id, kind: .screenshot, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(seconds), title: title, subtitle: subtitle,
                                      symbol: symbol, tintHex: Self.tintHex)))
    }
}
