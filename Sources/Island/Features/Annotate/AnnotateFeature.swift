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
            guard let self, let model, !model.isSaving else { return }
            model.commitPendingEdits()
            let saving = model.document
            Task { @MainActor in
                // Marks added while it was saving stay open, unsaved, rather than being closed away.
                if await self.save(model), model.document == saving { controller?.window?.close() }
            }
        }
        model.onCopy = { [weak self, weak model] in
            guard let self, let model else { return }
            model.commitPendingEdits()
            Task { @MainActor in await self.copy(model) }
        }
        controller.onClosed = { [weak self] in self?.closed(item.id) }
        if windows.isEmpty { previousApp = CaptureOverlayController.frontmostOtherApp() }
        Self.installEditMenu()
        windows[item.id] = controller
        controller.showWindow(nil)
        // In front even when macOS declines to activate Island (opened from the background).
        controller.window?.orderFrontRegardless()
        controller.window?.makeFirstResponder(canvas)
        NSApp.activate()
    }

    /// Debug (`annotate=done`): Done on every open editor, as if Return were pressed.
    func doneAll() {
        for controller in windows.values { controller.model.onDone() }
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

    /// Done: renders, writes over the tray copy, copies when set, refreshes the card and the tray thumbnail. The render,
    /// the PNG and the write run off the main thread (stress test item 3), the Done button showing Saving meanwhile.
    /// False keeps the window open (writing failed, or the item was removed and not saved again).
    func save(_ model: AnnotateModel) async -> Bool {
        let item = model.item
        let target = AnnotateSave.target(for: item, hasChanges: model.hasChanges)
        if target == .skip { return true }
        guard !model.isSaving else { return false }
        model.isSaving = true
        defer { model.isSaving = false }
        // The document as it is now, so the PNG and its point size agree even if an edit lands while it renders.
        let document = model.document
        guard let output = await rendered(model, document: document) else { return failed("Could not save the capture") }
        let pointSize = document.renderedSize
        if case .newCopy(let name) = target {
            // A macOS screenshot or a non-PNG is never overwritten (final review I-3): the edit is a new tray copy.
            guard let copy = tray.addCapture(output.png, name: name) else { return failed("Could not save the capture") }
            finishSave(output, pointSize: pointSize, item: copy)
            return true
        }
        guard tray.items.contains(where: { $0.id == item.id }), let url = tray.fileURL(for: item) else {
            let alert = NSAlert()
            alert.messageText = "This capture was removed from the tray"
            alert.addButton(withTitle: "Save as New")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn,
                  let copy = tray.addCapture(output.png, name: item.name) else { return false }
            finishSave(output, pointSize: pointSize, item: copy)
            return true
        }
        let png = output.png
        let written = await Task.detached(priority: .userInitiated) {
            (try? png.write(to: url, options: .atomic)) != nil
        }.value
        guard written else { return failed("Could not save the capture") }
        finishSave(output, pointSize: pointSize, item: item)
        return true
    }

    private func finishSave(_ output: (image: CGImage, png: Data), pointSize: CGSize, item: TrayItem) {
        if Prefs.bool(.captureCopy) { Task { @MainActor in await CaptureFeature.copyToPasteboard(output.png) } }
        tray.thumbnails.invalidate(item.id)
        tray.objectWillChange.send()
        capture.refreshCard(for: item, image: output.image, pointSize: pointSize)
    }

    func copy(_ model: AnnotateModel) async {
        if let output = await rendered(model) { await CaptureFeature.copyToPasteboard(output.png) }
    }

    /// The document drawn at full size and its PNG, made off the main thread.
    private func rendered(_ model: AnnotateModel, document: MarkDocument? = nil) async -> (image: CGImage, png: Data)? {
        let document = document ?? model.document, image = model.image, scale = model.imageScale
        return await Task.detached(priority: .userInitiated) { () -> (image: CGImage, png: Data)? in
            guard let rendered = MarkRenderer.render(document, image: image, imageScale: scale),
                  let png = MarkRenderer.png(rendered, pointSize: document.renderedSize) else { return nil }
            return (rendered, png)
        }.value
    }

    private func failed(_ message: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        return false
    }

    func renderSample() {
        guard let (_, image, scale, size) = newestCapture(),
              let rendered = MarkRenderer.render(MarkRenderer.sample(imageSize: size), image: image, imageScale: scale),
              let png = MarkRenderer.png(rendered, pointSize: size) else { return }
        try? png.write(to: IslandPaths.support().appendingPathComponent("annotate-sample.png"))
    }

    /// Island has no menu bar of its own; the editor needs an Edit menu so ⌘X, ⌘C, ⌘V, ⌘A and ⌘Z reach a text being
    /// typed (final review I-5). Installed once.
    static func installEditMenu() {
        guard NSApp.mainMenu == nil else { return }
        let main = NSMenu()
        // The first item is the app menu; it stays empty so ⌘Q never quits Island from an editor.
        let appItem = NSMenuItem()
        appItem.submenu = NSMenu()
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        NSApp.mainMenu = main
    }
}
