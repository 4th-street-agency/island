import AppKit
import IslandCore
import os

/// Live markup during one recording (Isaac 2026-12-21: "live annotation", "fading marks"): the recorded marks window,
/// the ring at the pointer, and the keyboard and pointer while drawing. `CaptureFeature` starts it when a recording
/// goes live and stops it when the recording ends by any path. Nothing here needs the top island: it works the same on
/// a display with only the edge rail.
///
/// Never call `NSApp.activate()` from here: the app in front stays there, a full screen Space stays put, and Island's
/// own windows, which are recorded, never jump forward.
@MainActor
final class LiveMarkupController: LiveMarksSource {
    /// The marks window came on screen: the recording must take it in.
    var onMarksShown: () -> Void = {}
    /// Whether the pointer is in the video.
    var showsRecordedCursor: (Bool) -> Void = { _ in }
    /// Holds Esc as a hotkey with a handler, lets it go with nil.
    var holdEscape: ((() -> Void)?) -> Void = { _ in }

    private(set) var session = LiveMarkupSession(storedTool: "", colorIndex: 0, keep: false)
    private var marksWindow: LiveMarksWindow?
    private var ringWindow: MarkupRingWindow?
    private var hintWindow: MarkupHintWindow?
    private var displayID: UInt32 = 0
    /// What is recorded, in the display's local points, for `debug`'s sample.
    private var area = CGRect.zero
    /// The app in front when the ring opened.
    private var previousApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []
    private let log = Logger(subsystem: "com.4thstreet.island", category: "record")

    // MARK: The recording

    /// `area` is in CoreGraphics global points on `display`, or nil for the whole display.
    func start(on display: CaptureDisplay, area: CGRect?) {
        stop()
        guard let screen = CaptureFeature.screen(for: display.id) else {
            log.error("markup.noScreen \(display.id, privacy: .public)")
            return
        }
        displayID = display.id
        self.area = area.map { CaptureGeometry.localRect($0, on: display) } ?? CGRect(origin: .zero, size: display.frame.size)
        session = LiveMarkupSession(storedTool: Prefs.string(.captureMarkupTool),
                                    colorIndex: Prefs.int(.captureMarkupColor), keep: Prefs.bool(.captureMarkupKeep))
        let marks = LiveMarksWindow(screen: screen)
        marks.marksView.source = self
        marksWindow = marks
        let ring = MarkupRingWindow()
        ring.onChoose = { [weak self] item in self?.choose(item) }
        ring.onEscape = { [weak self] in self?.escape() }
        ring.onUndo = { [weak self] in self?.undo() }
        ring.onClose = { [weak self] in self?.closeRing() }
        // On the next turn, once a click on the marks window that took the keyboard has been handled.
        ring.onLostKey = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.ringLostKey() } }
        }
        ringWindow = ring
        hintWindow = MarkupHintWindow()
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.escape() }
            },
            center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                               queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensChanged() }
            },
        ]
        marks.orderFrontRegardless()
        onMarksShown()
    }

    /// The recording ended: both windows go, mid stroke or with the ring open, and Esc, the pointer and the keyboard
    /// are given back.
    func stop() {
        guard let marks = marksWindow, let ring = ringWindow else { return }
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
        // First, so nothing the windows report while they close reaches the session.
        marksWindow = nil
        ringWindow = nil
        hintWindow?.tearDown()
        hintWindow = nil
        let wasIdle = session.mode == .idle
        // Only matters when the display went and the recording goes on: a stream that is stopping ignores it.
        if session.mode.capturesPointer { showsRecordedCursor(true) }
        session.escape()
        holdEscape(nil)
        let hadKeyboard = marks.hasKeyboard || ring.hasKeyboard
        ring.tearDown()
        marks.tearDown()
        restoreFocus(hadKeyboard: hadKeyboard)
        if !wasIdle { log.info("markup.mode idle") }
    }

    private func screensChanged() {
        guard let marks = marksWindow else { return }
        guard let screen = CaptureFeature.screen(for: displayID) else {
            log.error("markup.noScreen \(self.displayID, privacy: .public)")
            stop()
            return
        }
        // Also posted for changes that move nothing (brightness headroom on an XDR display): those never end drawing.
        guard marks.frame != screen.frame else { return }
        escape()
        marks.setFrame(screen.frame, display: true)
        marks.marksView.needsDisplay = true
    }

    // MARK: Input

    /// ⌥D: opens the ring, or closes it without choosing.
    func shortcut() { change { $0.shortcut(); return false } }
    func escape() { change { $0.escape(); return false } }
    func closeRing() { change { $0.closeRing(); return false } }
    func undo() { change { $0.undo(now: Date()) } }
    func marksLostKey() { change { $0.marksLostKey(); return false } }

    /// From the ring, or by key while drawing, which a label at the pointer confirms.
    func choose(_ item: MarkupRingItem) {
        let mode = session.mode
        change { $0.choose(item, now: Date()) }
        guard let hint = MarkupHint(item, from: mode, in: session),
              let screen = CaptureFeature.screen(for: displayID) else { return }
        hintWindow?.show(hint, pointer: NSEvent.mouseLocation, in: screen.visibleFrame)
    }

    func finishMark(_ mark: Mark) {
        change { $0.finishMark(mark, now: Date()); return false }
    }

    /// Called by the marks view, which erases what this removed.
    func pruneMarks(at now: Date) -> Bool { session.prune(at: now) }

    private func ringLostKey() {
        // It may have the keyboard again already.
        guard let marks = marksWindow, let ring = ringWindow, !ring.hasKeyboard else { return }
        change { $0.ringLostKey(toMarks: marks.hasKeyboard); return false }
    }

    // MARK: Applying

    /// Every change to the session goes through here. `edit` returns whether it removed marks.
    private func change(_ edit: (inout LiveMarkupSession) -> Bool) {
        guard marksWindow != nil else { return }
        let old = session
        let removed = edit(&session)
        guard removed || session != old else { return }
        apply(from: old, removed: removed)
    }

    /// Brings the windows, Esc, the recorded pointer and the preferences in line with the session. Moving the keyboard
    /// between the windows reports lost keys back here; those find the mode already changed and do nothing.
    private func apply(from old: LiveMarkupSession, removed: Bool) {
        guard let marks = marksWindow, let ring = ringWindow, let screen = CaptureFeature.screen(for: displayID) else {
            // The display is gone and drawing would have no way to show it: let everything go, from what was applied.
            session = old
            stop()
            return
        }
        let mode = session.mode
        if old.mode == .idle, mode != .idle { previousApp = CaptureOverlayController.frontmostOtherApp() }
        if mode.holdsEscape != old.mode.holdsEscape {
            holdEscape(mode.holdsEscape ? { [weak self] in self?.escape() } : nil)
        }
        if mode.capturesPointer != old.mode.capturesPointer {
            marks.takesKeyboard = mode.capturesPointer
            marks.marksView.capturesPointer = mode.capturesPointer
            showsRecordedCursor(!mode.capturesPointer)
        }
        if mode != .drawing { hintWindow?.hide() }
        if mode.ringIsOpen {
            if old.mode.ringIsOpen {
                ring.update(session)
            } else {
                let margin = MarkupRingWindow.plateMargin
                let room = screen.visibleFrame.insetBy(dx: margin, dy: margin)
                ring.show(center: MarkupRing.center(pointer: NSEvent.mouseLocation, visibleFrame: room), session: session)
            }
        } else if mode == .drawing {
            // Before the ring closes, so the keyboard goes straight from one to the other.
            if !marks.hasKeyboard { marks.makeKeyAndOrderFront(nil) }
            ring.dismiss()
        } else {
            let hadKeyboard = marks.hasKeyboard || ring.hasKeyboard
            ring.dismiss()
            // Off and on screen again for a moment, so the recording is told once more.
            if marks.giveKeyboardBack() { onMarksShown() }
            restoreFocus(hadKeyboard: hadKeyboard)
        }
        if session.tool != old.tool { Prefs.set(session.tool.rawValue, .captureMarkupTool) }
        if session.colorIndex != old.colorIndex { Prefs.set(session.colorIndex, .captureMarkupColor) }
        if session.keep != old.keep { Prefs.set(session.keep, .captureMarkupKeep) }
        marks.marksView.refresh(removed: removed)
        if mode != old.mode { marks.marksView.modeChanged() }
        if mode != old.mode { log.info("markup.mode \(Self.name(mode), privacy: .public)") }
    }

    /// The app that was in front gets the keyboard back if Island came to the front meanwhile and still had it; when
    /// something else took it, that is where it stays.
    private func restoreFocus(hadKeyboard: Bool) {
        if hadKeyboard, NSApp.isActive, let previousApp, !previousApp.isTerminated { previousApp.activate() }
        previousApp = nil
    }

    private static func name(_ mode: LiveMarkupMode) -> String {
        switch mode {
        case .idle: return "idle"
        case .ring(let returnsToDrawing): return returnsToDrawing ? "ring over drawing" : "ring"
        case .drawing: return "drawing"
        }
    }

    // MARK: Debug

    /// `island://debug?markup=`: `ring`, `keep`, `clear`, `close`, and `sample`, one mark of every ring tool inside the
    /// recorded area. Does nothing unless recording.
    func debug(_ command: String) {
        switch command {
        case "ring": shortcut()
        case "keep": choose(.keep)
        case "clear": choose(.clear)
        case "close": escape()
        case "sample":
            guard marksWindow != nil else { return }
            change { session in
                for mark in Self.sample(in: area) { session.add(mark, now: Date()) }
                return false
            }
            log.info("markup.sample")
        default: break
        }
    }

    private static func sample(in area: CGRect) -> [Mark] {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: area.minX + area.width * x, y: area.minY + area.height * y)
        }
        func box(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
            CGRect(origin: p(x, y), size: CGSize(width: area.width * width, height: area.height * height))
        }
        let wave = (0..<24).map { p(0.08 + CGFloat($0) * 0.01, 0.2 + sin(CGFloat($0) / 3) * 0.05) }
        let shapes: [MarkShape] = MarkupRing.tools.compactMap { tool in
            switch tool {
            case .pencil: return .pencil(MarkGeometry.smoothed(wave))
            case .highlighter: return .highlighter([p(0.08, 0.4), p(0.32, 0.4)])
            case .arrow: return .arrow(start: p(0.1, 0.75), end: p(0.3, 0.58), bend: nil, style: .straight)
            case .rectangle: return .rectangle(box(0.7, 0.12, 0.2, 0.2), filled: false)
            case .ellipse: return .ellipse(box(0.7, 0.6, 0.2, 0.25))
            case .spotlight: return .spotlight(box(0.4, 0.35, 0.22, 0.3))
            default: return nil
            }
        }
        return shapes.enumerated().map { index, shape in
            Mark(shape: shape, color: MarkupRing.colors[index % MarkupRing.colors.count], width: .medium)
        }
    }
}
