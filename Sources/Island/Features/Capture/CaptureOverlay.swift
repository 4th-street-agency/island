import AppKit
import IslandCore

/// One borderless window per display for choosing what to capture: above everything (screen saver level), on every
/// Space and over full screen apps, taking the keyboard while it is open.
final class CaptureOverlayWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isReleasedWhenClosed = false
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

/// Opens and closes the overlay windows. Island is activated while they are open so Escape and Return reach them,
/// and the app that was in front gets the keyboard back when they close.
@MainActor
final class CaptureOverlayController {
    static let shared = CaptureOverlayController()

    private var windows: [CaptureOverlayWindow] = []
    private var previousApp: NSRunningApplication?

    var isOpen: Bool { !windows.isEmpty }

    /// Debug only (`island://debug?capture=overlay`): a 35% dim on every display with a label, closed by Escape or
    /// `capture=close`. Proves the windows sit above full screen apps before anything is built on them.
    func showProof() {
        open { _ in ProofView() }
    }

    func open(content: (NSScreen) -> NSView) {
        close()
        previousApp = NSWorkspace.shared.frontmostApplication
        for screen in NSScreen.screens {
            let window = CaptureOverlayWindow(screen: screen)
            let view = content(screen)
            view.frame = CGRect(origin: .zero, size: screen.frame.size)
            window.contentView = view
            windows.append(window)
            window.orderFrontRegardless()
        }
        NSApp.activate()
        let mouse = NSEvent.mouseLocation
        (windows.first { $0.frame.contains(mouse) } ?? windows.first)?.makeKeyAndOrderFront(nil)
    }

    func close() {
        guard !windows.isEmpty else { return }
        for window in windows { window.orderOut(nil) }
        windows = []
        previousApp?.activate()
        previousApp = nil
    }
}

/// The proof's content: the dim and a label; Escape closes.
private final class ProofView: NSView {
    override var acceptsFirstResponder: Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.withAlphaComponent(0.35).setFill()
        bounds.fill()
        let text = "Capture overlay. Press Escape." as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold),
                                                         .foregroundColor: NSColor.white]
        let size = text.size(withAttributes: attributes)
        text.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2), withAttributes: attributes)
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { CaptureOverlayController.shared.close() } else { super.keyDown(with: event) }
    }
}
