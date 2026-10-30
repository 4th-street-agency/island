import AppKit
import AVFoundation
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
        recording = RecordingFlow(hub: hub, tray: tray)
        recording.copyAfterRecording = { [weak self] in self?.options.copyAfterCapture ?? true }
        // Above the recording's own activity (97), so a warning during the countdown is seen.
        recording.peek = { [weak self] title, subtitle, symbol in
            self?.peek(id: "capture.record.peek", title: title, subtitle: subtitle, symbol: symbol, seconds: 3, priority: 98)
        }
        recording.onFinished = { [weak self] item, url, duration, copied in
            self?.recordingFinished(item: item, url: url, duration: duration, copied: copied)
        }
        // The face bubble shows from the countdown on, inside what is being recorded.
        recording.showBubble = { [weak self] display, rect in
            let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
            self?.bubble.show(in: CaptureGeometry.appKitRect(fromCG: rect ?? display.frame, primaryHeight: primaryHeight))
        }
        recording.hideBubble = { [weak self] in self?.bubble.hide() }
        bubble.onUnavailable = { [weak self] reason in
            self?.peek(id: "capture.record.peek", title: reason, subtitle: "Recording without the camera",
                       symbol: "video.slash.fill", seconds: 4, priority: 98)
        }
        bubble.onShown = { [weak self] in self?.recording.bubbleShown() }
        hub.everySecond { [weak self] now in
            guard let self, self.card != nil, self.policy.shouldClose(at: now) else { return }
            self.card = nil
        }
        hub.everySecond { [weak self] now in self?.tickTimer(now) }
        PinnedCaptures.shared.saveFolder = { [weak self] in self?.saveFolder ?? FileManager.default.homeDirectoryForCurrentUser }
        startShortcuts()
    }

    func syncWithPrefs() {
        var next = CaptureOptions()
        next.freezeScreen = Prefs.bool(.captureFreeze)
        next.windowShadow = Prefs.bool(.captureWindowShadow)
        next.hideDesktopIcons = Prefs.bool(.captureHideDesktopIcons)
        next.copyAfterCapture = Prefs.bool(.captureCopy)
        let seconds = Prefs.double(.captureCardSeconds)
        next.cardSeconds = seconds > 0 ? seconds : nil
        let folder = Prefs.string(.captureSaveFolder)
        next.saveFolder = folder.isEmpty ? nil : URL(fileURLWithPath: folder, isDirectory: true)
        options = next
        if lastArea == nil { lastArea = CaptureArea(stored: Prefs.string(.captureLastArea)) }
        // Switched off in Settings > General > Features: every shortcut is let go and nothing is showing.
        let on = FeatureSwitch.capture.isOn
        let bindings = on ? Dictionary(uniqueKeysWithValues: CaptureAction.allCases.compactMap { action in
            CaptureShortcut(stored: Prefs.string(.captureShortcut(for: action))).map { (action, $0) }
        }) : [:]
        if !on {
            cancelTimer()
            if card != nil { dismissCard() }
        }
        if bindings != shortcuts {
            shortcuts = bindings
            applyShortcuts()
        }
    }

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

    /// The last area captured, for Retake.
    var lastArea: CaptureArea? {
        didSet { if let lastArea, lastArea != oldValue { Prefs.set(lastArea.stored, .captureLastArea) } }
    }
    private var stillTimer: Timer?

    /// ⌥⇧4: stills of every display (the magnifier's source, and the image itself when frozen), then the overlay.
    func startArea(recording purpose: Bool = false) {
        guard ready(), !CaptureOverlayController.shared.isOpen else { return }
        // Set only once the overlay will open, so a refused Record Area never turns the next ⌥⇧4 into a recording
        // (final review I5).
        overlayPurpose = purpose ? .record : .capture
        let displays = CaptureEngine.displays()
        busy = true
        Task { @MainActor in
            var stills: [UInt32: CGImage] = [:]
            for display in displays {
                if let shot = try? await CaptureEngine.capture(display: display, rect: nil,
                                                               hideDesktopIcons: options.hideDesktopIcons) {
                    stills[display.id] = shot.image
                }
            }
            busy = false
            let overlay = CaptureOverlayController.shared
            overlay.onDisplayChange = { [weak self] in
                self?.peek(id: "capture.failed", title: "Display changed", symbol: "display", seconds: 3)
            }
            overlay.selectArea(displays: displays, stills: stills, freeze: options.freezeScreen,
                               onWindowMode: { [weak self] in self?.switchToWindowMode(displays: displays) },
                               completion: { [weak self] result in self?.overlayFinished(result, stills: stills) })
            if !options.freezeScreen { startStillRefresh(displays: displays) }
        }
    }

    /// Live mode: the magnifier's still of the display under the pointer, every 0.5 s while the overlay is open.
    private func startStillRefresh(displays: [CaptureDisplay]) {
        stillTimer?.invalidate()
        stillTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, CaptureOverlayController.shared.isOpen else { timer.invalidate(); return }
                guard let display = CaptureGeometry.display(containing: Self.pointer(), in: displays) else { return }
                Task { @MainActor in
                    if let shot = try? await CaptureEngine.capture(display: display, rect: nil,
                                                                   hideDesktopIcons: self.options.hideDesktopIcons) {
                        CaptureOverlayController.shared.updateStill(shot.image, for: display.id)
                    }
                }
            }
        }
    }

    private func overlayFinished(_ result: CaptureOverlayController.Result, stills: [UInt32: CGImage]) {
        stillTimer?.invalidate()
        stillTimer = nil
        let purpose = overlayPurpose
        overlayPurpose = .capture
        if purpose == .record {
            switch result {
            case .cancelled: return
            case .area(let rect, let display): recording.start(display: display, rect: rect)
            case .window(let id, _): recordWindowArea(id)
            }
            return
        }
        switch result {
        case .cancelled:
            return
        case .area(let rect, let display):
            lastArea = CaptureArea(rect: rect, displayID: display.id, displayFrame: display.frame)
            if options.freezeScreen, let still = stills[display.id],
               let crop = still.cropping(to: CaptureGeometry.pixelRect(rect, on: display)) {
                finish(CaptureEngine.Shot(image: crop, pointSize: rect.size), mode: .area)
            } else {
                // Live: one display refresh after the overlay is gone.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
                    MainActor.assumeIsolated { self?.capture(rect: rect, on: display) }
                }
            }
        case .window(let id, let app):
            capture(windowID: id, app: app)
        }
    }

    /// A window picked in record mode: its frame on screen, recorded as an area (window recording is a later round).
    private func recordWindowArea(_ id: CGWindowID) {
        guard let info = (CGWindowListCopyWindowInfo([.optionIncludingWindow], id) as? [[String: Any]])?.first,
              let bounds = info[kCGWindowBounds as String] as? [String: CGFloat],
              let x = bounds["X"], let y = bounds["Y"], let w = bounds["Width"], let h = bounds["Height"] else { return }
        let rect = CGRect(x: x, y: y, width: w, height: h)
        guard let display = CaptureGeometry.display(containing: CGPoint(x: rect.midX, y: rect.midY),
                                                    in: CaptureEngine.displays()) else { return }
        recording.start(display: display, rect: CaptureGeometry.clamp(rect, to: display))
    }

    private func switchToWindowMode(displays: [CaptureDisplay]) {
        stillTimer?.invalidate()
        stillTimer = nil
        CaptureOverlayController.shared.pickWindow(displays: displays) { [weak self] result in
            self?.overlayFinished(result, stills: [:])
        }
    }

    /// The capture menu's Window item.
    func startWindow() {
        guard ready(), !CaptureOverlayController.shared.isOpen else { return }
        switchToWindowMode(displays: CaptureEngine.displays())
    }

    private let hotkeys = HotkeyCenter()
    var shortcuts: [CaptureAction: CaptureShortcut] = Dictionary(
        uniqueKeysWithValues: CaptureAction.allCases.map { ($0, CaptureShortcut.defaultFor($0)) })
    @Published private(set) var failedShortcuts: Set<CaptureAction> = []
    /// Set by the window controller: the island's bottom centre in AppKit screen points, where the menu drops from.
    var menuAnchor: () -> NSPoint? = { nil }
    private var timerEnd: Date?

    /// Call once from `init` (after the stored properties are set).
    private func startShortcuts() {
        hotkeys.onPress = { [weak self] action in self?.perform(action) }
        applyShortcuts()
    }

    func applyShortcuts() {
        failedShortcuts = hotkeys.register(shortcuts)
    }

    func perform(_ action: CaptureAction) {
        guard !isOnBreak() else { return }
        switch action {
        case .fullscreen: captureFullscreen()
        case .area: startArea()
        case .menu: timerEnd == nil ? showMenu() : cancelTimer()
        case .retake: retake()
        case .record: toggleRecording()
        }
    }

    let recording: RecordingFlow
    let bubble = CameraBubble()

    /// Counting down to or making a screen recording: breaks hold while it is true.
    var isRecordingScreen: Bool { recording.isActive }

    /// ⌥⇧7: starts a full screen recording of the display under the pointer, or stops the one running. While the last
    /// take is still being written it says so (stress test item 10).
    func toggleRecording() {
        switch recording.shortcut {
        case .busy:
            peekFinishing()
        case .stop:
            recording.stop()
        case .start:
            guard ready(), let display = CaptureGeometry.display(containing: Self.pointer(), in: CaptureEngine.displays())
            else { return }
            recording.start(display: display, rect: nil)
        }
    }

    /// "Record Area": the area overlay picks the rectangle, then the recording starts on it. The free space is checked
    /// before the overlay, so an area is never picked for nothing.
    func startRecordingArea() {
        switch recording.shortcut {
        case .busy: peekFinishing()
        case .stop: return
        case .start: if recording.hasRoom() { startArea(recording: true) }
        }
    }

    private func peekFinishing() {
        peek(id: "capture.record.peek", title: "Finishing the last recording", symbol: "hourglass", seconds: 3, priority: 98)
    }

    /// Recordings a quit or a crash left in the temporary folder (stress test item 1): any that play go into the tray,
    /// with a peek. Called once from launch, a few seconds in, so a copy of Island that is quitting has finished its own.
    func recoverRecordings(after delay: TimeInterval = 5) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(delay))
            let folder = FileManager.default.temporaryDirectory
            let found = await Task.detached(priority: .utility) { () -> [URL] in
                let keys: [URLResourceKey] = [.contentModificationDateKey]
                let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)) ?? []
                let now = Date()
                return urls.filter { url in
                    guard let modified = try? url.resourceValues(forKeys: Set(keys)).contentModificationDate else { return false }
                    return RecordingRecovery.isCandidate(name: url.lastPathComponent, modified: modified, now: now)
                }
            }.value
            var recovered = 0
            for url in found where url != recording.currentFile {
                guard await RecordingFlow.inspect(url).plays, url != recording.currentFile,
                      tray.addRecording(url, name: url.lastPathComponent) != nil else { continue }
                recovered += 1
            }
            guard recovered > 0 else { return }
            peek(id: "capture.record.peek", title: recovered == 1 ? "Recovered a recording" : "Recovered \(recovered) recordings",
                 subtitle: "In the tray", symbol: "tray.and.arrow.down.fill", seconds: 4, priority: 98)
        }
    }

    private enum OverlayPurpose { case capture, record }
    private var overlayPurpose = OverlayPurpose.capture

    /// The tray item and file are in: the card shows the recording's first frame, length (the file's own, stress test
    /// item 11) and size.
    private func recordingFinished(item: TrayItem, url: URL, duration: TimeInterval, copied: Bool) {
        Task { @MainActor in
            let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
            let frame = await Self.firstFrame(of: url)
            card = Card(item: item, title: "Recording", pointSize: .zero, copied: copied, savedURL: nil,
                        thumbnail: frame, duration: duration, bytes: bytes)
            policy = CaptureCardPolicy(autoClose: options.cardSeconds)
            policy.opened(at: Date(), hovered: pointerOverIsland)
            publishCard()
        }
    }

    func fileURL(for card: Card) -> URL? { tray.fileURL(for: card.item) }

    /// A recording's first frame at the card's size, decoded off the main thread.
    private static func firstFrame(of url: URL) async -> NSImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        let side = CGFloat(CaptureGeometry.thumbnailMaxPixel(fitting: CaptureCardBody.thumbnailSize, scale: 2))
        generator.maximumSize = CGSize(width: side, height: side)
        guard let image = try? await generator.image(at: CMTime(value: 1, timescale: 10)).image else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: CGFloat(image.width) / 2, height: CGFloat(image.height) / 2))
    }

    let recorder = ScreenRecorder()

    /// Debug: records `seconds` of the display under the pointer (or `rect`) to the temporary folder and logs the path.
    func debugRecord(seconds: TimeInterval, rect: CGRect?, microphone: Bool, systemAudio: Bool) {
        let point = rect.map { CGPoint(x: $0.midX, y: $0.midY) } ?? Self.pointer()
        guard ready(), !recorder.isRecording,
              let display = CaptureGeometry.display(containing: point, in: CaptureEngine.displays()) else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RecordingNaming.trayName(at: Date()))
        let area = rect.map { CaptureGeometry.clamp($0, to: display) }
        Task { @MainActor in
            do {
                try await recorder.start(display: display, rect: area, microphone: microphone, systemAudio: systemAudio, to: url)
                try await Task.sleep(for: .seconds(seconds))
                let file = try await recorder.stop()
                NSLog("Island debug recording: %@", file.path)
            } catch {
                NSLog("Island debug recording failed: %@", String(describing: error))
            }
        }
    }

    func retake() {
        guard let area = lastArea, let display = area.resolve(in: CaptureEngine.displays()) else {
            startArea()
            return
        }
        capture(rect: area.rect, on: display)
    }

    // MARK: Menu (⌥⇧5)

    func showMenu() {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func item(_ title: String, _ handler: @escaping () -> Void) -> NSMenuItem {
            let item = CaptureMenuItem(title: title, handler: handler)
            menu.addItem(item)
            return item
        }
        _ = item("Area") { [weak self] in self?.startArea() }
        _ = item("Window") { [weak self] in self?.startWindow() }
        _ = item("Fullscreen") { [weak self] in self?.captureFullscreen() }
        menu.addItem(.separator())
        if recording.shortcut == .busy {
            item("Finishing the last recording") {}.isEnabled = false
        } else if recording.isActive {
            _ = item("Stop Recording") { [weak self] in self?.recording.stop() }
        } else {
            _ = item("Record Screen") { [weak self] in self?.toggleRecording() }
            _ = item("Record Area") { [weak self] in self?.startRecordingArea() }
        }
        for (title, key) in [("Microphone", PrefKey.captureRecordMicrophone), ("System Audio", .captureRecordSystemAudio),
                             ("Camera", .captureRecordCamera)] {
            let toggle = item(title) { Prefs.set(!Prefs.bool(key), key) }
            toggle.state = Prefs.bool(key) ? .on : .off
            toggle.indentationLevel = 1
        }
        menu.addItem(.separator())
        let timer = NSMenuItem(title: "Timer", action: nil, keyEquivalent: "")
        let seconds = NSMenu()
        for length in [3, 5, 10] {
            seconds.addItem(CaptureMenuItem(title: "\(length) seconds") { [weak self] in self?.startTimer(seconds: length) })
        }
        timer.submenu = seconds
        menu.addItem(timer)
        let retake = item("Retake last area") { [weak self] in self?.retake() }
        retake.isEnabled = lastArea != nil
        if hasLockedPins {
            menu.addItem(.separator())
            _ = item("Unlock pinned captures") { [weak self] in self?.unlockPins() }
        }
        // The menu needs Island active; the app in front gets the keyboard back after it (final review #3).
        let previous = CaptureOverlayController.frontmostOtherApp()
        NSApp.activate()
        // Centred under the island, so it drops down from it.
        let anchor = menuAnchor()
        let point = anchor.map { NSPoint(x: $0.x - menu.size.width / 2, y: $0.y) } ?? NSEvent.mouseLocation
        menu.popUp(positioning: nil, at: point, in: nil)
        let overlay = CaptureOverlayController.shared
        if overlay.isOpen {
            if overlay.previousApp == nil { overlay.previousApp = previous }
        } else {
            previous?.activate()
        }
    }

    // MARK: Timer

    func startTimer(seconds: Int) {
        guard ready() else { return }
        timerEnd = Date().addingTimeInterval(TimeInterval(seconds))
        publishTimer(now: Date())
    }

    func cancelTimer() {
        timerEnd = nil
        hub.send(.remove(id: Self.timerID))
    }

    /// Called every second from the hub tick (added to `init` in Step 3).
    private func tickTimer(_ now: Date) {
        guard let end = timerEnd else { return }
        if now >= end {
            cancelTimer()
            captureFullscreen()
        } else {
            publishTimer(now: now)
        }
    }

    private func publishTimer(now: Date) {
        guard let end = timerEnd else { return }
        let left = max(1, Int(end.timeIntervalSince(now).rounded(.up)))
        hub.send(.upsert(LiveActivity(id: Self.timerID, kind: .screenshot, presentation: .compact, startedAt: now,
                                      subtitle: "Capture in \(left)", symbol: "timer", tintHex: "#FF9F0A",
                                      priority: 96)))
    }

    // MARK: Private

    private func ready() -> Bool {
        guard FeatureSwitch.capture.isOn, !isOnBreak(), !busy else { return false }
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

    struct Card: Equatable {
        let item: TrayItem
        let title: String
        let pointSize: CGSize
        var copied: Bool
        var savedURL: URL?
        let thumbnail: NSImage?
        /// A screen recording's length and size (2026-10-26); nil for a screenshot.
        var duration: TimeInterval? = nil
        var bytes: Int64 = 0

        var isRecording: Bool { duration != nil }

        var detail: String {
            guard let duration else { return CaptureText.detail(size: pointSize, copied: copied, saved: savedURL != nil) }
            let base = RecordingText.detail(duration: duration, bytes: bytes, copied: false)
            return savedURL != nil ? "\(base) · Saved" : (copied ? "\(base) · Copied" : base)
        }
    }

    @Published private(set) var card: Card?
    private var policy = CaptureCardPolicy(autoClose: 6)
    /// Whether the pointer is over the island, from `AppModel.pointerInside`.
    private var pointerOverIsland = false

    private func show(item: TrayItem, shot: CaptureEngine.Shot, mode: CaptureMode, copied: Bool) {
        let thumbnail = tray.fileURL(for: item).flatMap(NSImage.init(contentsOf:))
        card = Card(item: item, title: mode.title, pointSize: shot.pointSize, copied: copied, savedURL: nil,
                    thumbnail: thumbnail)
        policy = CaptureCardPolicy(autoClose: options.cardSeconds)
        policy.opened(at: Date(), hovered: pointerOverIsland)
        publishCard()
    }

    /// Debug (`capture=card`): the card for the newest capture in the tray.
    func showNewestCard() {
        guard let item = tray.items.first(where: { $0.name.hasPrefix("Island Capture") }),
              let url = tray.fileURL(for: item), let image = NSImage(contentsOf: url) else { return }
        card = Card(item: item, title: CaptureMode.area.title, pointSize: image.size, copied: false, savedURL: nil,
                    thumbnail: image)
        policy = CaptureCardPolicy(autoClose: options.cardSeconds)
        policy.opened(at: Date(), hovered: pointerOverIsland)
        publishCard()
    }

    func cardHover(_ inside: Bool) {
        pointerOverIsland = inside
        guard card != nil else { return }
        policy.hover(inside, at: Date())
        publishCard()
    }

    func dismissCard() {
        guard card != nil else { return }
        card = nil
        hub.send(.remove(id: Self.cardID))
    }

    func copy() {
        guard var card, let url = tray.fileURL(for: card.item) else { return }
        if card.isRecording {
            // The file itself, so Slack and Finder take it as an upload or a copy.
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([url as NSURL])
        } else {
            guard let png = try? Data(contentsOf: url) else { return }
            Self.copyToPasteboard(png)
        }
        card.copied = true
        self.card = card
    }

    /// Writes the PNG to the save folder; once saved, shows it in Finder instead.
    func save() {
        guard var card, let source = tray.fileURL(for: card.item) else { return }
        if let saved = card.savedURL {
            NSWorkspace.shared.activateFileViewerSelecting([saved])
            return
        }
        let folder = saveFolder
        let name = card.isRecording ? card.item.name : CaptureNaming.savedName(at: card.item.addedAt)
        let url = CaptureNaming.unique(name, in: folder) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        do {
            try FileManager.default.copyItem(at: source, to: url)
            card.savedURL = url
            self.card = card
        } catch {
            peek(id: "capture.failed", title: "Could not save", symbol: "exclamationmark.triangle.fill", seconds: 3)
        }
    }

    var saveFolder: URL {
        options.saveFolder ?? ScreenshotFiles.directory(
            fromDefaultsValue: UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location"),
            home: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Set by `AppModel`: opens the editor (piece 2).
    var onEdit: ((TrayItem) -> Void)?

    func edit() {
        guard let card else { return }
        if card.isRecording {
            // A recording opens in QuickTime Player; there is no editor for it in this round.
            if let url = tray.fileURL(for: card.item) {
                NSWorkspace.shared.open([url], withApplicationAt: URL(fileURLWithPath: "/System/Applications/QuickTime Player.app"),
                                        configuration: NSWorkspace.OpenConfiguration())
            }
            dismissCard()
            return
        }
        onEdit?(card.item)
        dismissCard()
    }

    /// An edit of `item` was saved: the card, if it shows it, takes the new image and size.
    func refreshCard(for item: TrayItem) {
        guard var card, card.item.id == item.id, let url = tray.fileURL(for: item),
              let image = NSImage(contentsOf: url) else { return }
        card = Card(item: card.item, title: card.title, pointSize: image.size, copied: card.copied,
                    savedURL: nil, thumbnail: image)
        self.card = card
    }

    /// Preview, until piece 2's editor replaces it.
    func open() {
        guard let card, let url = tray.fileURL(for: card.item) else { return }
        if let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Preview") {
            NSWorkspace.shared.open([url], withApplicationAt: preview, configuration: NSWorkspace.OpenConfiguration())
        } else {
            NSWorkspace.shared.open(url)
        }
    }

    func pin() {
        guard let card, let image = card.thumbnail else { return }
        PinnedCaptures.shared.pin(image: image, pointSize: card.pointSize)
        dismissCard()
    }

    var hasLockedPins: Bool { PinnedCaptures.shared.hasLocked }

    func unlockPins() {
        PinnedCaptures.shared.unlockAll()
    }

    /// Removes it from the tray; a saved copy and the clipboard history entry stay.
    func delete() {
        guard let card else { return }
        tray.remove(card.item)
        dismissCard()
    }

    /// While the card's thumbnail is being dragged: the drag watcher leaves it alone (final review #2).
    private(set) var isDraggingCard = false
    /// Set by the window controller: whether the pointer is over the island right now.
    var pointerIsOverIsland: () -> Bool = { false }
    private var dragPoll: Timer?

    /// The thumbnail's drag. Drag sessions swallow mouse events, so the end is found by polling the button; a drop
    /// outside the island (another app, Finder) closes the card.
    func dragProvider() -> NSItemProvider {
        guard let card else { return NSItemProvider() }
        isDraggingCard = true
        dragPoll?.invalidate()
        dragPoll = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, NSEvent.pressedMouseButtons & 1 == 0 else { return }
                timer.invalidate()
                self.dragPoll = nil
                self.isDraggingCard = false
                if !self.pointerIsOverIsland() { self.dismissCard() }
            }
        }
        return tray.dragProvider(for: card.item)
    }

    private func publishCard() {
        guard let card else { return }
        hub.send(.upsert(LiveActivity(id: Self.cardID, kind: .screenshot, presentation: .card,
                                      startedAt: card.item.addedAt, expiresAt: policy.closesAt, title: card.title,
                                      symbol: "camera.viewfinder", tintHex: Self.tintHex, priority: 96)))
    }

    /// PNG and TIFF only, never a file URL, so clipboard history keeps it as an image (Review Focus 4). Written as an
    /// ordinary copy, not through `ClipboardFeature`'s own-write path, so history records it.
    static func copyToPasteboard(_ png: Data) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(png, forType: .png)
        if let tiff = NSBitmapImageRep(data: png)?.tiffRepresentation { pasteboard.setData(tiff, forType: .tiff) }
    }

    func peek(id: String, title: String, subtitle: String? = nil, symbol: String, seconds: TimeInterval,
              priority: Int? = nil) {
        let now = Date()
        hub.send(.upsert(LiveActivity(id: id, kind: .screenshot, presentation: .peek, startedAt: now,
                                      expiresAt: now.addingTimeInterval(seconds), title: title, subtitle: subtitle,
                                      symbol: symbol, tintHex: Self.tintHex, priority: priority)))
    }
}

/// An `NSMenuItem` that runs a closure.
final class CaptureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError("not used") }

    @objc private func run() { handler() }
}
