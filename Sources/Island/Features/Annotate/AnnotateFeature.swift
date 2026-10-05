import AppKit
import IslandCore

/// Opens editors for tray items and saves them back (Task 9 completes it).
@MainActor
final class AnnotateFeature {
    let tray: TrayFeature
    let capture: CaptureFeature

    init(tray: TrayFeature, capture: CaptureFeature) {
        self.tray = tray
        self.capture = capture
    }

    /// The newest capture in the tray, its image and its scale (pixels per point).
    func newestCapture() -> (TrayItem, CGImage, CGFloat, CGSize)? {
        guard let item = tray.items.first(where: { $0.kind == .image }),
              let url = tray.fileURL(for: item) else { return nil }
        return load(url).map { (item, $0.0, $0.1, $0.2) }
    }

    /// The image at `url`, its scale and its size in points.
    func load(_ url: URL) -> (CGImage, CGFloat, CGSize)? {
        guard let rep = NSImageRep(contentsOf: url) as? NSBitmapImageRep, let image = rep.cgImage else { return nil }
        let points = rep.size.width > 0 ? rep.size : CGSize(width: rep.pixelsWide, height: rep.pixelsHigh)
        return (image, CGFloat(rep.pixelsWide) / points.width, points)
    }

    private var windows: [UUID: AnnotateWindowController] = [:]
    private var previousApp: NSRunningApplication?

    /// Opens the editor for a tray image; an item already open comes forward. `sample` places one mark of every kind.
    func open(_ item: TrayItem, sample: Bool = false) {
        if let existing = windows[item.id] {
            existing.window?.makeKeyAndOrderFront(nil)
            existing.window?.orderFrontRegardless()
            NSApp.activate()
            return
        }
        guard let url = tray.fileURL(for: item), let (image, scale, size) = load(url) else {
            capture.peek(id: "annotate.failed", title: "Could not open the capture", symbol: "exclamationmark.triangle.fill",
                         seconds: 3)
            return
        }
        let document = sample ? MarkRenderer.sample(imageSize: size) : MarkDocument(imageSize: size)
        let model = AnnotateModel(item: item, image: image, imageScale: scale, document: document)
        let canvas = AnnotateCanvasView(model: model)
        let controller = AnnotateWindowController(model: model, canvas: canvas)
        model.onClose = { [weak controller] in controller?.window?.performClose(nil) }
        model.onDone = { [weak self, weak controller, weak model] in
            guard let self, let controller, let model else { return }
            if self.save(model) { controller.window?.close() }
        }
        model.onCopy = { [weak self, weak model] in
            guard let self, let model else { return }
            self.copy(model)
        }
        controller.onClosed = { [weak self] in self?.closed(item.id) }
        if windows.isEmpty { previousApp = CaptureOverlayController.frontmostOtherApp() }
        windows[item.id] = controller
        controller.showWindow(nil)
        // In front even when macOS declines to activate Island (opened from the background).
        controller.window?.orderFrontRegardless()
        controller.window?.makeFirstResponder(canvas)
        NSApp.activate()
    }

    func closeAll() {
        for controller in windows.values {
            controller.window?.delegate = nil
            controller.close()
        }
        windows = [:]
        previousApp?.activate()
        previousApp = nil
    }

    private func closed(_ id: UUID) {
        windows[id] = nil
        if windows.isEmpty {
            previousApp?.activate()
            previousApp = nil
        }
    }

    /// Task 9 writes the tray file; until then Done keeps the window open.
    func save(_ model: AnnotateModel) -> Bool { false }

    /// Task 9 copies; until then Copy does nothing.
    func copy(_ model: AnnotateModel) {}

    func renderSample() {
        guard let (_, image, scale, size) = newestCapture(),
              let rendered = MarkRenderer.render(MarkRenderer.sample(imageSize: size), image: image, imageScale: scale),
              let png = MarkRenderer.png(rendered, pointSize: size) else { return }
        try? png.write(to: IslandPaths.support().appendingPathComponent("annotate-sample.png"))
    }
}
