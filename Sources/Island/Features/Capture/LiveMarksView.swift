import AppKit
import IslandCore

/// What the marks window draws and reports to: `LiveMarkupController`.
@MainActor
protocol LiveMarksSource: AnyObject {
    var session: LiveMarkupSession { get }
    func finishMark(_ shape: MarkShape, id: UUID)
    /// Drops the marks that have faded out; true when any did.
    func pruneMarks(at now: Date) -> Bool
    func closeRing()
    func escape()
    func undo()
    func marksLostKey()
}

/// The live marks over the recorded display (Isaac 2026-12-21: "live annotation", "fading marks"). Tagged for the
/// recording, so the marks are in the video. A non-activating panel, so drawing takes the keyboard while the app in
/// front stays there. It sits under the menu bar, the island and the edge rail, so a recording can still be stopped
/// from any of them while drawing.
final class LiveMarksWindow: NSPanel {
    let marksView: LiveMarksView
    /// True while live markup draws, or has its ring open over the drawing. At rest the window stays on screen but must never pick the keyboard up.
    var takesKeyboard = false
    /// Tracked rather than read from `isKeyWindow`, which may still be true inside `resignKey`: giving the keyboard back
    /// then would take it from whatever was just clicked.
    private(set) var hasKeyboard = false

    init(screen: NSScreen) {
        marksView = LiveMarksView(frame: CGRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
                   defer: false)
        identifier = ScreenRecorder.includedWindowIdentifier
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        // The edge rail and the island wake on the pointer moves Island receives. While this window has the mouse they
        // would get none without this, and on a rail only display the rail's Stop Recording would be out of reach.
        acceptsMouseMovedEvents = true
        marksView.autoresizingMask = [.width, .height]
        contentView = marksView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }
    /// The whole display, under the menu bar too: AppKit would keep a window below the menu bar's level clear of it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func becomeKey() {
        super.becomeKey()
        hasKeyboard = true
    }

    /// The keyboard went elsewhere (the rail, the menu bar, a notification, another display): drawing ends.
    override func resignKey() {
        hasKeyboard = false
        super.resignKey()
        marksView.source?.marksLostKey()
    }

    /// Hands the keyboard back to the app in front: ordering a non-activating panel out and straight back in is what
    /// does that (as `IslandWindowController` does on collapse). True when it had it.
    func giveKeyboardBack() -> Bool {
        takesKeyboard = false
        guard hasKeyboard else { return false }
        orderOut(nil)
        orderFrontRegardless()
        return true
    }

    func tearDown() {
        marksView.tearDown()
        takesKeyboard = false
        ignoresMouseEvents = true
        orderOut(nil)
        close()
    }
}

/// Draws the marks and turns drags into them. Flipped, so its points are the display's local points, y down, as `Mark`
/// expects.
final class LiveMarksView: NSView {
    weak var source: LiveMarksSource?

    /// The window takes the mouse, under a crosshair. Turned off mid drag, the drag is dropped.
    var capturesPointer = false {
        didSet {
            guard capturesPointer != oldValue else { return }
            window?.ignoresMouseEvents = !capturesPointer
            if !capturesPointer {
                NSCursor.arrow.set()
                dropDrag()
            }
        }
    }

    private struct Drag {
        let id: UUID
        let tool: MarkTool
        let start: CGPoint
        var points: [CGPoint]
    }

    private var drag: Drag?
    /// The mark being drawn, always at full strength.
    private var inProgress: Mark?
    /// Exists only while a mark is fading: it retains the view.
    private var link: CADisplayLink?
    /// Waits for the next mark to start fading.
    private var fadeTimer: Timer?

    override init(frame: NSRect) {
        super.init(frame: frame)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .cursorUpdate], owner: self))
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }

    func tearDown() {
        source = nil
        capturesPointer = false
        dropDrag()
        stopClock()
    }

    private func stopClock() {
        link?.invalidate()
        link = nil
        fadeTimer?.invalidate()
        fadeTimer = nil
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let source, let context = NSGraphicsContext.current?.cgContext else { return }
        let visible = source.session.marks.visible(at: Date(), drawing: inProgress)
        // The dim comes first, over nothing, so clearing its holes leaves them clear at any strength. One transparency
        // layer the size of the display drew the same picture in 80 ms on a 5K display (measured 2026-12-22).
        let dim = LiveMarks.spotlightDim(visible)
        if dim.opacity > 0 {
            context.setFillColor(CGColor(gray: 0, alpha: MarkGeometry.spotlightDim * dim.opacity))
            context.fill(bounds)
            for hole in dim.holes { context.clear(hole) }
        }
        // Each mark in its own layer, so the highlighter's own 0.4 cannot override the fade.
        for item in visible where !item.mark.shape.drawsUnderMarks {
            let area = Self.redrawArea(of: item.mark)
            guard area.intersects(dirtyRect) else { continue }
            context.saveGState()
            context.setAlpha(item.opacity)
            context.beginTransparencyLayer(in: area, auxiliaryInfo: nil)
            MarkRenderer.drawMark(item.mark, in: context)
            context.endTransparencyLayer()
            context.restoreGState()
        }
    }

    private static func redrawArea(of mark: Mark) -> CGRect {
        MarkGeometry.redrawBounds(of: mark, textBounds: MarkRenderer.textBounds).insetBy(dx: -8, dy: -8)
    }

    /// Marks for redraw where `marks` are, or everything when one is a spotlight, whose dim covers the display.
    private func redraw(_ marks: [Mark]) {
        if marks.contains(where: MarkGeometry.redrawsEverything) {
            needsDisplay = true
        } else {
            for mark in marks { setNeedsDisplay(Self.redrawArea(of: mark)) }
        }
    }

    // MARK: Fading

    /// Call after any change to the session. `removed`: a mark is gone (undo, Clear), so all of it is erased.
    func refresh(removed: Bool) {
        guard let source else { return stopClock() }
        // The ring opened mid stroke (the shortcut, with the button still down): the stroke is dropped now, so neither
        // Clear nor a new tool leaves it on screen, and letting go does not finish it.
        if source.session.mode != .drawing { dropDrag() }
        let now = Date()
        let faded = source.pruneMarks(at: now)
        let marks = source.session.marks
        if removed || faded { needsDisplay = true } else { redraw(marks.visible(at: now).map(\.mark)) }
        fadeTimer?.invalidate()
        fadeTimer = nil
        if marks.isFading(at: now) {
            guard link == nil else { return }
            link = displayLink(target: self, selector: #selector(frame(_:)))
            link?.add(to: .main, forMode: .common)
            return
        }
        link?.invalidate()
        link = nil
        guard let next = marks.nextFadeStart(after: now) else { return }
        // A hair late, so the mark's hold is over by then however the dates round.
        let timer = Timer(fire: next.addingTimeInterval(0.005), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh(removed: false) }
        }
        RunLoop.main.add(timer, forMode: .common)
        fadeTimer = timer
    }

    @objc private func frame(_ link: CADisplayLink) { refresh(removed: false) }

    // MARK: Pointer

    override func resetCursorRects() {
        if capturesPointer { addCursorRect(bounds, cursor: cursor) }
    }

    override func cursorUpdate(with event: NSEvent) { if capturesPointer { cursor.set() } }
    override func mouseMoved(with event: NSEvent) { if capturesPointer { cursor.set() } }

    /// A crosshair to draw; an arrow while the ring is open over the drawing, where a click only closes the ring.
    private var cursor: NSCursor { source?.session.mode == .drawing ? .crosshair : .arrow }

    /// Call when the mode changed: no pointer move may come to bring the right pointer.
    func modeChanged() {
        window?.invalidateCursorRects(for: self)
        // The pointer may be on another display when a tool is picked by key.
        if capturesPointer, let window, window.frame.contains(NSEvent.mouseLocation) { cursor.set() }
    }

    override func mouseDown(with event: NSEvent) {
        guard capturesPointer, let source else { return }
        dropDrag()
        // The click that closes a reopened ring never starts a mark.
        if source.session.mode.ringIsOpen {
            source.closeRing()
            return
        }
        let point = convert(event.locationInWindow, from: nil)
        drag = Drag(id: UUID(), tool: source.session.tool, start: point, points: [point])
    }

    override func mouseDragged(with event: NSEvent) {
        guard var current = drag, let source else { return }
        let point = convert(event.locationInWindow, from: nil)
        current.points.append(point)
        drag = current
        let before = inProgress
        inProgress = shape(of: current, end: point, shift: event.modifierFlags.contains(.shift), finished: false).map {
            Mark(id: current.id, shape: $0, color: source.session.color, width: .medium)
        }
        redraw([before, inProgress].compactMap { $0 })
    }

    override func mouseUp(with event: NSEvent) {
        guard var current = drag, let source else { return }
        dropDrag()
        let end = convert(event.locationInWindow, from: nil)
        // A quick flick can end past its last drag event.
        if end != current.points.last { current.points.append(end) }
        guard MarkDrag.keeps(tool: current.tool, start: current.start, end: end),
              let shape = shape(of: current, end: end, shift: event.modifierFlags.contains(.shift), finished: true)
        else { return }
        source.finishMark(shape, id: current.id)
    }

    private func shape(of drag: Drag, end: CGPoint, shift: Bool, finished: Bool) -> MarkShape? {
        MarkDrag.shape(tool: drag.tool, start: drag.start, points: drag.points, end: end, shift: shift,
                       finished: finished, arrowStyle: .straight)
    }

    private func dropDrag() {
        if let inProgress { redraw([inProgress]) }
        drag = nil
        inProgress = nil
    }

    // MARK: Keys

    /// Esc normally arrives as a hotkey (`HotkeyCenter.setEscape`); here it covers a registration macOS refused.
    private func action(_ event: NSEvent) -> LiveMarkupKey { event.markupKey(ringOpen: false) }

    override func keyDown(with event: NSEvent) {
        switch action(event) {
        case .escape: source?.escape()
        case .undo: source?.undo()
        case .passThrough: super.keyDown(with: event)
        case .choose, .ignore: break
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard action(event) == .undo else { return false }
        source?.undo()
        return true
    }
}

extension NSEvent {
    /// This key press as live markup reads it.
    func markupKey(ringOpen: Bool) -> LiveMarkupKey {
        MarkupRing.keyAction(characters: charactersIgnoringModifiers ?? "", isEscape: keyCode == 53,
                             command: modifierFlags.contains(.command), control: modifierFlags.contains(.control),
                             option: modifierFlags.contains(.option), shift: modifierFlags.contains(.shift),
                             ringOpen: ringOpen)
    }
}
