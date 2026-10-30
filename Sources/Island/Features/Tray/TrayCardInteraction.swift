import AppKit
import SwiftUI
import IslandCore

/// A tray card's clicks, right-click menu and drag, in AppKit: SwiftUI's own drag carries one item, and a selection
/// needs one drag carrying every file (spec "Dragging").
struct TrayCardInteraction: NSViewRepresentable {
    let tray: TrayFeature
    let onClick: (NSEvent.ModifierFlags, Int) -> Void
    let dragItems: () -> [TrayItem]
    let menu: () -> NSMenu

    func makeNSView(context: Context) -> TrayCardInteractionView {
        let view = TrayCardInteractionView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: TrayCardInteractionView, context: Context) {
        view.tray = tray
        view.onClick = onClick
        view.dragItems = dragItems
        view.makeMenu = menu
    }
}

final class TrayCardInteractionView: NSView, NSDraggingSource {
    weak var tray: TrayFeature?
    var onClick: (NSEvent.ModifierFlags, Int) -> Void = { _, _ in }
    var dragItems: () -> [TrayItem] = { [] }
    var makeMenu: () -> NSMenu = { NSMenu() }
    private var downEvent: NSEvent?
    private var dragging = false
    /// This press already found nothing to drag (and said so once).
    private var refused = false

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragging = false
        refused = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, !refused, let down = downEvent, let tray else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        guard hypot(b.x - a.x, b.y - a.y) > 3 else { return }
        let items = dragItems()
        // What actually moves: missing files drop out here, so the drag image and its count match the drop.
        let moving = items.compactMap { item in tray.pasteboardWriter(for: item).map { (item, $0) } }
        let writers = moving.map(\.1)
        guard !writers.isEmpty else {
            refused = true
            tray.reportMissing(items.filter(tray.isMissing))
            return
        }
        dragging = true
        let image = TrayDragImage.make(items: moving.map(\.0), tray: tray)
        let start = convert(a, from: nil)
        let frame = CGRect(x: start.x - 40, y: start.y - 40, width: 80, height: 80)
        let draggingItems = writers.enumerated().map { index, writer -> NSDraggingItem in
            let item = NSDraggingItem(pasteboardWriter: writer)
            item.setDraggingFrame(frame, contents: index == 0 ? image : nil)
            return item
        }
        tray.beginDragOut()
        beginDraggingSession(with: draggingItems, event: down, source: self)
    }

    override func mouseUp(with event: NSEvent) {
        defer { downEvent = nil }
        guard !dragging, let down = downEvent else { return }
        onClick(down.modifierFlags, event.clickCount)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        makeMenu()
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        tray?.endDragOut(dropped: operation != [])
    }
}

/// Up to three thumbnails stacked, with a count when more than one item moves. `items` are exactly what is dragged.
@MainActor
enum TrayDragImage {
    static func make(items: [TrayItem], tray: TrayFeature) -> NSImage {
        let image = NSImage(size: NSSize(width: 80, height: 80))
        image.lockFocus()
        for (index, item) in items.prefix(3).enumerated().reversed() {
            let thumbnail = picture(for: item, tray: tray)
            let rect = NSRect(x: 6 + CGFloat(index) * 5, y: 14 - CGFloat(index) * 5, width: 60, height: 60)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: rect, xRadius: 9, yRadius: 9).addClip()
            thumbnail.draw(in: rect)
            NSGraphicsContext.restoreGraphicsState()
        }
        if items.count > 1 {
            let text = "\(items.count)" as NSString
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11, weight: .bold),
                                                             .foregroundColor: NSColor.white]
            let size = text.size(withAttributes: attributes)
            let badge = NSRect(x: 80 - size.width - 16, y: 80 - 20, width: size.width + 12, height: 18)
            NSColor.systemRed.setFill()
            NSBezierPath(roundedRect: badge, xRadius: 9, yRadius: 9).fill()
            text.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2), withAttributes: attributes)
        }
        image.unlockFocus()
        return image
    }

    /// The card's thumbnail when there is one, else the file's icon; links and text get their own type icons
    /// rather than the disk icon.
    private static func picture(for item: TrayItem, tray: TrayFeature) -> NSImage {
        if let thumbnail = tray.thumbnails.images[item.id] { return thumbnail }
        switch item.kind {
        case .file, .image:
            if let path = tray.fileURL(for: item)?.path { return NSWorkspace.shared.icon(forFile: path) }
            return NSWorkspace.shared.icon(for: item.kind == .image ? .image : .data)
        case .link:
            return NSWorkspace.shared.icon(for: .internetShortcut)
        case .text:
            return NSWorkspace.shared.icon(for: .plainText)
        }
    }
}
