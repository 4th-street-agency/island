import AppKit
import IslandCore

/// Captures pinned above other windows (spec "Pinned captures"). Not kept across relaunches.
@MainActor
final class PinnedCaptures {
    static let shared = PinnedCaptures()
    private var windows: [PinnedCaptureWindow] = []
    /// Set by `CaptureFeature`: the Capture page's save folder.
    var saveFolder: () -> URL = { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop") }
    /// Set by `CaptureFeature`: a peek for the pin menu's Save, with the saved file or nil when it failed (stress test
    /// item 9: it failed silently).
    var onSaved: (URL?) -> Void = { _ in }

    var hasLocked: Bool { windows.contains { $0.isLocked } }

    /// Opens on `screen`, the capture's own display (stress test item 9), or the main screen when it is gone. `source`
    /// is the PNG the pin shows, which Save and Copy reuse while it still exists.
    func pin(image: NSImage, pointSize: CGSize, source: URL? = nil, on screen: NSScreen? = nil) {
        guard let screen = screen ?? NSScreen.main else { return }
        let limit = CGSize(width: screen.visibleFrame.width * 0.6, height: screen.visibleFrame.height * 0.6)
        let fit = min(1, limit.width / pointSize.width, limit.height / pointSize.height)
        let size = CGSize(width: (pointSize.width * fit).rounded(), height: (pointSize.height * fit).rounded())
        let origin = CGPoint(x: screen.visibleFrame.midX - size.width / 2, y: screen.visibleFrame.midY - size.height / 2)
        let window = PinnedCaptureWindow(image: image, frame: CGRect(origin: origin, size: size), fullSize: pointSize)
        window.onClose = { [weak self, weak window] in self?.windows.removeAll { $0 === window } }
        window.saveFolder = saveFolder
        window.source = source
        window.onSaved = { [weak self] url in self?.onSaved(url) }
        windows.append(window)
        window.makeKeyAndOrderFront(nil)
    }

    func unlockAll() {
        for window in windows where window.isLocked { window.setLocked(false) }
    }
}

final class PinnedCaptureWindow: NSPanel {
    let fullSize: CGSize
    private(set) var isLocked = false
    var onClose: () -> Void = {}
    var saveFolder: () -> URL = { FileManager.default.homeDirectoryForCurrentUser }
    /// The PNG shown, if it came from one.
    var source: URL?
    var onSaved: (URL?) -> Void = { _ in }
    private let imageView: NSImageView
    private let closeButton: NSButton

    init(image: NSImage, frame: CGRect, fullSize: CGSize) {
        self.fullSize = fullSize
        imageView = NSImageView(image: image)
        closeButton = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "Close")!,
                               target: nil, action: nil)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel, .resizable], backing: .buffered,
                   defer: false)
        level = .floating
        // Panels hide when their app deactivates by default; a pin stays whatever is in front.
        hidesOnDeactivate = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        let container = PinnedContentView(frame: CGRect(origin: .zero, size: frame.size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 12
        container.layer?.masksToBounds = true
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.frame = container.bounds
        imageView.autoresizingMask = [.width, .height]
        container.addSubview(imageView)
        closeButton.isBordered = false
        closeButton.contentTintColor = .white
        closeButton.target = self
        closeButton.action = #selector(closePin)
        closeButton.frame = CGRect(x: 8, y: frame.height - 28, width: 20, height: 20)
        closeButton.autoresizingMask = [.maxXMargin, .minYMargin]
        closeButton.isHidden = true
        container.addSubview(closeButton)
        container.onHover = { [weak self] inside in self?.closeButton.isHidden = !inside }
        container.menuProvider = { [weak self] in self?.contextMenu() }
        contentView = container
    }

    override var canBecomeKey: Bool { true }

    func setLocked(_ locked: Bool) {
        isLocked = locked
        ignoresMouseEvents = locked
    }

    @objc private func closePin() {
        orderOut(nil)
        onClose()
    }

    override func keyDown(with event: NSEvent) {
        let step: CGFloat = event.modifierFlags.contains(.shift) ? 10 : 1
        switch event.keyCode {
        case 53: closePin()
        case 123: setFrameOrigin(CGPoint(x: frame.minX - step, y: frame.minY))
        case 124: setFrameOrigin(CGPoint(x: frame.minX + step, y: frame.minY))
        case 125: setFrameOrigin(CGPoint(x: frame.minX, y: frame.minY - step))
        case 126: setFrameOrigin(CGPoint(x: frame.minX, y: frame.minY + step))
        case 29 where event.modifierFlags.contains(.command): resize(to: 1)
        default: super.keyDown(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        resize(by: 1 + event.scrollingDeltaY * 0.01)
    }

    override func magnify(with event: NSEvent) {
        resize(by: 1 + event.magnification)
    }

    private func resize(by factor: CGFloat) {
        let width = max(80, frame.width * factor)
        resize(to: width / fullSize.width)
    }

    /// `scale` of the capture's point size, about the window's centre.
    private func resize(to scale: CGFloat) {
        let size = CGSize(width: (fullSize.width * scale).rounded(), height: (fullSize.height * scale).rounded())
        setFrame(CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2, width: size.width,
                        height: size.height), display: true)
    }

    private func contextMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(withTitle: "Copy", action: #selector(copyImage), keyEquivalent: "").target = self
        menu.addItem(withTitle: "Save", action: #selector(saveImage), keyEquivalent: "").target = self
        let opacity = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for percent in [100, 75, 50, 25] {
            let item = sub.addItem(withTitle: "\(percent)%", action: #selector(setOpacity(_:)), keyEquivalent: "")
            item.target = self
            item.tag = percent
            item.state = Int((alphaValue * 100).rounded()) == percent ? .on : .off
        }
        opacity.submenu = sub
        menu.addItem(opacity)
        menu.addItem(withTitle: "Lock", action: #selector(lock), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(closePin), keyEquivalent: "").target = self
        return menu
    }

    /// The pin's PNG, read or encoded off the main thread: the source file while it exists, else the image itself.
    private func pngData() async -> Data? {
        let source = source, image = imageView.image
        return await Task.detached(priority: .userInitiated) { () -> Data? in
            if let source, let data = try? Data(contentsOf: source) { return data }
            return image?.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
        }.value
    }

    @objc private func copyImage() {
        Task { @MainActor in
            guard let png = await pngData() else { return }
            await CaptureFeature.copyToPasteboard(png)
        }
    }

    @objc private func saveImage() {
        let url = CaptureNaming.unique(CaptureNaming.savedName(at: Date()), in: saveFolder()) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        Task { @MainActor in
            guard let png = await pngData() else { return onSaved(nil) }
            let saved = await Task.detached(priority: .userInitiated) { (try? png.write(to: url)) != nil }.value
            onSaved(saved ? url : nil)
        }
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        alphaValue = CGFloat(sender.tag) / 100
    }

    @objc private func lock() {
        setLocked(true)
    }
}

/// Shows the close button on hover and offers the right-click menu.
private final class PinnedContentView: NSView {
    var onHover: (Bool) -> Void = { _ in }
    var menuProvider: () -> NSMenu? = { nil }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { onHover(true) }
    override func mouseExited(with event: NSEvent) { onHover(false) }
    override func menu(for event: NSEvent) -> NSMenu? { menuProvider() }
}
