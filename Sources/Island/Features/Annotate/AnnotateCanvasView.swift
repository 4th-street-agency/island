import AppKit
import Combine
import IslandCore

/// Where the image sits in the view: points of the image times `scale`, from `origin` (view points, y down).
struct CanvasLayout {
    let scale: CGFloat
    let origin: CGPoint
    /// The image rect drawn: the crop's when cropped, the whole image while cropping.
    let shown: CGRect

    func toImage(_ p: CGPoint) -> CGPoint {
        CGPoint(x: (p.x - origin.x) / scale + shown.minX, y: (p.y - origin.y) / scale + shown.minY)
    }

    func toView(_ p: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + (p.x - shown.minX) * scale, y: origin.y + (p.y - shown.minY) * scale)
    }

    func toView(_ r: CGRect) -> CGRect {
        let a = toView(r.origin)
        return CGRect(x: a.x, y: a.y, width: r.width * scale, height: r.height * scale)
    }
}

/// The editor's canvas (spec "The window" and "Editing"): draws the image and marks through `MarkRenderer` and turns
/// the mouse and keys into model changes.
final class AnnotateCanvasView: NSView {
    let model: AnnotateModel
    private var observation: AnyCancellable?
    /// While drawing, moving or reshaping: the document as it will be committed on mouse up.
    private var live: MarkDocument?
    private var drag: Drag?
    private var pan: CGPoint = .zero
    private(set) var textField: NSTextField?
    private var cropAspect: CGFloat?

    private enum Drag {
        case drawing(id: UUID, tool: MarkTool, start: CGPoint, points: [CGPoint])
        case moving(id: UUID, last: CGPoint)
        case reshaping(id: UUID, handle: MarkHandle)
        case cropping(start: CGPoint)
        case croppingHandle(MarkHandle)
    }

    init(model: AnnotateModel) {
        self.model = model
        super.init(frame: .zero)
        observation = model.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.needsDisplay = true }
        }
        // Final review C-1: a text still being typed is committed before Done, Copy, closing or any toolbar action.
        model.commitPendingEdits = { [weak self] in self?.endTextEditing() }
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Cursor

    /// The cursor says what a press does (Isaac 2026-10-07): resize arrows over the selected mark's handles, a hand
    /// over a mark it would move, else the arrow (the crosshair while drawing would hide the mark under it).
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for area in trackingAreas { removeTrackingArea(area) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .cursorUpdate, .activeAlways, .inVisibleRect],
                                       owner: self))
    }

    override func mouseMoved(with event: NSEvent) { updateCursor(event) }
    override func cursorUpdate(with event: NSEvent) { updateCursor(event) }

    private func updateCursor(_ event: NSEvent) {
        cursor(at: event).set()
    }

    private func cursor(at event: NSEvent) -> NSCursor {
        guard drag == nil, textField == nil, model.cropDraft == nil, model.tool != .crop else { return .arrow }
        let viewPoint = convert(event.locationInWindow, from: nil)
        if let id = model.selection, let mark = model.document.mark(id: id), let h = handle(at: viewPoint, of: mark) {
            return Self.cursor(for: h)
        }
        let hit = MarkGeometry.hitTest(imagePoint(event), in: model.document, textBounds: MarkRenderer.textBounds,
                                       reach: MarkHitReach.forTool(model.tool), viewScale: layout.scale)
        return hit == nil ? .arrow : .openHand
    }

    private static func cursor(for handle: MarkHandle) -> NSCursor {
        let positions: [NSCursor.FrameResizePosition] = [.topLeft, .top, .topRight, .right, .bottomRight, .bottom,
                                                         .bottomLeft, .left]
        switch handle {
        case .box(let index) where positions.indices.contains(index):
            return .frameResize(position: positions[index], directions: .all)
        default:
            return .crosshair
        }
    }

    // MARK: Layout

    var shownRect: CGRect {
        model.cropping ? CGRect(origin: .zero, size: model.document.imageSize) : model.document.canvasRect
    }

    var fitScale: CGFloat {
        let shown = shownRect
        let room = bounds.insetBy(dx: 30, dy: 30)
        return max(0.01, min(room.width / shown.width, room.height / shown.height, 1))
    }

    var layout: CanvasLayout {
        let shown = shownRect
        let scale = model.zoom ?? fitScale
        let size = CGSize(width: shown.width * scale, height: shown.height * scale)
        let origin = CGPoint(x: (bounds.width - size.width) / 2 + pan.x, y: (bounds.height - size.height) / 2 + pan.y)
        return CanvasLayout(scale: scale, origin: origin, shown: shown)
    }

    private var document: MarkDocument { live ?? model.document }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        NSColor(white: 0.86, alpha: 1).setFill()
        bounds.fill()
        let layout = layout
        let frame = layout.toView(layout.shown)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: 4), blur: 12, color: CGColor(gray: 0, alpha: 0.2))
        context.setFillColor(.white)
        context.fill(frame)
        context.restoreGState()
        context.saveGState()
        context.clip(to: frame)
        context.translateBy(x: layout.origin.x, y: layout.origin.y)
        context.scaleBy(x: layout.scale, y: layout.scale)
        context.translateBy(x: -layout.shown.minX, y: -layout.shown.minY)
        MarkRenderer.draw(document, image: model.image, imageScale: model.imageScale, in: context,
                          effects: model.effects, hiding: model.editingText, previewEffects: live != nil)
        context.restoreGState()
        if let draft = model.cropDraft { drawCrop(draft, layout: layout, frame: frame, context: context) }
        if let id = model.selection, let mark = document.mark(id: id) { drawSelection(mark, layout: layout, context: context) }
    }

    private func drawSelection(_ mark: Mark, layout: CanvasLayout, context: CGContext) {
        let handles = MarkGeometry.handles(of: mark)
        context.setStrokeColor(NSColor.controlAccentColor.cgColor)
        context.setLineWidth(1)
        if handles.isEmpty {
            context.setLineDash(phase: 0, lengths: [4, 3])
            context.stroke(layout.toView(MarkGeometry.bounds(of: mark, textBounds: MarkRenderer.textBounds)).insetBy(dx: -3, dy: -3))
            context.setLineDash(phase: 0, lengths: [])
            return
        }
        for handle in handles {
            let p = layout.toView(MarkGeometry.position(of: handle, in: mark))
            let r = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
            context.setFillColor(.white)
            context.fill(r)
            context.stroke(r)
        }
    }

    private func drawCrop(_ draft: CGRect, layout: CanvasLayout, frame: CGRect, context: CGContext) {
        let hole = layout.toView(draft)
        context.addRect(frame)
        context.addRect(hole)
        context.setFillColor(CGColor(gray: 0, alpha: 0.5))
        context.fillPath(using: .evenOdd)
        context.setStrokeColor(.white)
        context.setLineWidth(1)
        context.stroke(hole)
        let mark = Mark(shape: .rectangle(draft, filled: false), color: .red, width: .thin)
        for index in 0..<8 {
            let p = layout.toView(MarkGeometry.position(of: .box(index), in: mark))
            let r = CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)
            context.setFillColor(.white)
            context.fill(r)
        }
    }

    // MARK: Mouse

    private func imagePoint(_ event: NSEvent) -> CGPoint {
        layout.toImage(convert(event.locationInWindow, from: nil))
    }

    /// A handle of the selected mark within 6 view points of `viewPoint`.
    private func handle(at viewPoint: CGPoint, of mark: Mark) -> MarkHandle? {
        MarkGeometry.handles(of: mark).first { handle in
            let p = layout.toView(MarkGeometry.position(of: handle, in: mark))
            return hypot(p.x - viewPoint.x, p.y - viewPoint.y) <= MarkGeometry.handleReach
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        if textField != nil { endTextEditing() }
        let point = imagePoint(event)
        let viewPoint = convert(event.locationInWindow, from: nil)
        if let draft = model.cropDraft {
            cropAspect = event.modifierFlags.contains(.shift) && draft.height > 0 ? draft.width / draft.height : nil
            let box = Mark(shape: .rectangle(draft, filled: false), color: .red, width: .thin)
            if let h = handle(at: viewPoint, of: box) { drag = .croppingHandle(h) } else { drag = .cropping(start: point) }
            return
        }
        if let id = model.selection, let mark = model.document.mark(id: id), let h = handle(at: viewPoint, of: mark) {
            drag = .reshaping(id: id, handle: h)
            live = model.document
            return
        }
        let hit = MarkGeometry.hitTest(point, in: model.document, textBounds: MarkRenderer.textBounds,
                                       reach: MarkHitReach.forTool(model.tool), viewScale: layout.scale)
        switch MarkPress.action(tool: model.tool, selection: model.selection, hit: hit, clickCount: event.clickCount) {
        case .editOrMove(let id):
            if case .text = model.document.mark(id: id)?.shape {
                editText(id)
                return
            }
            fallthrough
        case .move(let id):
            model.select(MarkPress.selected(from: hit, fallback: id))
            drag = .moving(id: id, last: point)
            live = model.document
            NSCursor.closedHand.set()
            return
        case .deselect:
            model.select(nil)
            return
        case .draw:
            break
        }
        switch model.tool {
        case .text:
            beginText(at: point)
        case .counter:
            let style = model.style(for: .counter)
            var next = model.document
            let mark = Mark(shape: .counter(center: point, number: 0), color: style.color, width: style.width)
            next.add(mark)
            model.commit(next, select: mark.id)
        default:
            let id = UUID()
            drag = .drawing(id: id, tool: model.tool, start: point, points: [point])
            live = model.document
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = imagePoint(event)
        let shift = event.modifierFlags.contains(.shift)
        switch drag {
        case .drawing(let id, let tool, let start, var points):
            points.append(point)
            drag = .drawing(id: id, tool: tool, start: start, points: points)
            var next = model.document
            if let mark = makeMark(id: id, tool: tool, start: start, points: points, end: point, shift: shift) {
                next.add(mark)
            }
            redrawLive(id, from: live, to: next)
            live = next
            return
        case .moving(let id, let last):
            guard var next = live, let mark = next.mark(id: id) else { return }
            next.replace(MarkGeometry.moved(mark, by: CGVector(dx: point.x - last.x, dy: point.y - last.y)))
            redrawLive(id, from: live, to: next)
            live = next
            drag = .moving(id: id, last: point)
            return
        case .reshaping(let id, let handle):
            guard var next = live, let mark = next.mark(id: id) else { return }
            next.replace(MarkGeometry.reshaped(mark, handle: handle, to: point, square: shift))
            redrawLive(id, from: live, to: next)
            live = next
            return
        case .cropping(let start):
            model.updateCropDraft(MarkGeometry.cropRect(from: start, to: point, imageSize: model.document.imageSize,
                                                        aspect: cropAspect))
        case .croppingHandle(let handle):
            guard let draft = model.cropDraft else { return }
            let box = Mark(shape: .rectangle(draft, filled: false), color: .red, width: .thin)
            if case .rectangle(let rect, _) = MarkGeometry.reshaped(box, handle: handle, to: point, square: false).shape {
                model.updateCropDraft(rect.intersection(CGRect(origin: .zero, size: model.document.imageSize)))
            }
        case nil:
            break
        }
        needsDisplay = true
    }

    /// Marks for redraw only where mark `id` was and is now (stress test: every drag frame redrew the whole capture),
    /// with room for its selection handles. A spotlight dims the whole image, so it still redraws everything.
    private func redrawLive(_ id: UUID, from old: MarkDocument?, to new: MarkDocument) {
        let marks = [old?.mark(id: id), new.mark(id: id)].compactMap { $0 }
        guard !marks.isEmpty, !marks.contains(where: MarkGeometry.redrawsEverything) else {
            needsDisplay = true
            return
        }
        let layout = layout
        let area = marks.map { MarkGeometry.redrawBounds(of: $0, textBounds: MarkRenderer.textBounds) }
            .filter { !$0.isNull }
            .reduce(CGRect.null) { $0.union($1) }
        guard !area.isNull else { return }
        setNeedsDisplay(layout.toView(area).insetBy(dx: -8, dy: -8))
    }

    override func mouseUp(with event: NSEvent) {
        defer {
            drag = nil
            live = nil
            needsDisplay = true
            updateCursor(event)
        }
        switch drag {
        case .drawing(let id, let tool, let start, let points):
            let end = imagePoint(event)
            let shift = event.modifierFlags.contains(.shift)
            guard hypot(end.x - start.x, end.y - start.y) >= 2 || tool == .pencil || tool == .highlighter,
                  let mark = makeMark(id: id, tool: tool, start: start, points: points, end: end, shift: shift, finished: true)
            else { return }
            var next = model.document
            next.add(mark)
            model.commit(next, select: id)
        case .moving(let id, _), .reshaping(let id, _):
            if let next = live { model.commit(next, select: id) }
        default:
            break
        }
    }

    /// The mark a drag draws so far; `finished` smooths pencil and highlighter strokes.
    private func makeMark(id: UUID, tool: MarkTool, start: CGPoint, points: [CGPoint], end: CGPoint, shift: Bool,
                          finished: Bool = false) -> Mark? {
        let style = model.style(for: tool)
        func box(_ make: (CGRect) -> MarkShape) -> MarkShape {
            make(MarkGeometry.rect(from: start, to: shift ? MarkGeometry.squared(from: start, to: end) : end))
        }
        let tip = shift ? MarkGeometry.snapped45(from: start, to: end) : end
        let shape: MarkShape
        switch tool {
        case .arrow:
            let bend = style.arrow == .curved ? MarkGeometry.defaultBend(start: start, end: tip) : nil
            shape = .arrow(start: start, end: tip, bend: bend, style: style.arrow)
        case .rectangle: shape = box { .rectangle($0, filled: false) }
        case .filledRectangle: shape = box { .rectangle($0, filled: true) }
        case .ellipse: shape = box { .ellipse($0) }
        case .line: shape = .line(start: start, end: tip)
        case .pencil, .highlighter:
            let path = shift ? [start, end] : (finished ? MarkGeometry.smoothed(points) : points)
            shape = tool == .pencil ? .pencil(path) : .highlighter(path)
        case .spotlight: shape = box { .spotlight($0) }
        case .blur: shape = box { .blur($0) }
        case .pixelate: shape = box { .pixelate($0) }
        default: return nil
        }
        return Mark(id: id, shape: shape, color: style.color, width: style.width)
    }

    // MARK: Zoom and pan

    override func magnify(with event: NSEvent) {
        let current = model.zoom ?? fitScale
        model.zoom = min(4, max(0.25, current * (1 + event.magnification)))
    }

    override func scrollWheel(with event: NSEvent) {
        guard model.zoom != nil else { return }
        pan.x += event.scrollingDeltaX
        pan.y += event.scrollingDeltaY
        needsDisplay = true
    }

    // MARK: Keys

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        let shift = event.modifierFlags.contains(.shift)
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "z": shift ? model.redo() : model.undo()
        case "c": if model.selection == nil { model.onCopy() }
        case "s": model.onDone()
        case "w": model.onClose()
        case "=", "+": model.zoomIn(from: model.zoom ?? fitScale); pan = .zero
        case "-": model.zoomOut(from: model.zoom ?? fitScale); pan = .zero
        case "0": model.zoomToFit(); pan = .zero
        default: return super.performKeyEquivalent(with: event)
        }
        needsDisplay = true
        return true
    }

    override func keyDown(with event: NSEvent) {
        let key: MarkKey
        switch event.keyCode {
        case 53: key = .escape
        case 36, 76: key = .returnKey
        case 51, 117: key = .delete
        case 123: key = .arrow(dx: -1, dy: 0, shift: event.modifierFlags.contains(.shift))
        case 124: key = .arrow(dx: 1, dy: 0, shift: event.modifierFlags.contains(.shift))
        case 125: key = .arrow(dx: 0, dy: 1, shift: event.modifierFlags.contains(.shift))
        case 126: key = .arrow(dx: 0, dy: -1, shift: event.modifierFlags.contains(.shift))
        default:
            guard let character = event.charactersIgnoringModifiers?.first else { return super.keyDown(with: event) }
            key = .character(character)
        }
        let state = MarkKeyState(editingText: textField != nil, cropping: model.cropping,
                                 hasSelection: model.selection != nil, tool: model.tool)
        switch MarkKeys.action(for: key, state: state) {
        case .typeIntoText: return
        case .endTextEditing: endTextEditing()
        case .applyCrop: model.applyCrop()
        case .cancelCrop: model.cancelCrop()
        case .clearSelection: model.select(nil)
        case .pointerTool: model.choose(.pointer, remember: false)
        case .close: model.onClose()
        case .done: model.onDone()
        case .chooseTool(let tool): model.choose(tool)
        case .deleteSelection: model.deleteSelection()
        case .nudge(let dx, let dy): model.nudge(dx: dx, dy: dy)
        case .none: super.keyDown(with: event)
        }
        needsDisplay = true
    }

    // MARK: Text

    /// A new text at `point` (image points), edited in place.
    func beginText(at point: CGPoint) {
        let style = model.style(for: .text)
        let mark = Mark(shape: .text(origin: point, string: "", style: style.text), color: style.color, width: style.width)
        // Not in the document until editing ends: an empty text is dropped.
        live = nil
        pendingText = mark
        showField(for: mark, isNew: true)
    }

    /// An existing text, edited in place (double-click).
    func editText(_ id: UUID) {
        guard let mark = model.document.mark(id: id) else { return }
        pendingText = mark
        showField(for: mark, isNew: false)
    }

    /// Return, Escape, a click elsewhere, Done, Copy, closing or a toolbar action: the text is committed to the current
    /// document, or removed when empty.
    func endTextEditing() {
        guard let field = textField, let mark = pendingText else { return }
        let string = field.stringValue
        textField = nil
        pendingText = nil
        window?.makeFirstResponder(self)
        field.removeFromSuperview()
        model.editingText = nil
        var next = model.document
        let existing = next.mark(id: mark.id)
        if string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if existing != nil {
                next.remove(id: mark.id)
                model.commit(next, select: nil)
            }
        } else if var edited = existing ?? Optional(mark), case .text(let origin, _, let style) = edited.shape {
            edited.shape = .text(origin: origin, string: string, style: style)
            if existing == nil { next.add(edited) } else { next.replace(edited) }
            model.commit(next, select: mark.id)
        }
        needsDisplay = true
    }

    private var pendingText: Mark?

    private func showField(for mark: Mark, isNew: Bool) {
        guard case .text(let origin, let string, let style) = mark.shape else { return }
        let layout = layout
        let attributes = MarkRenderer.attributes(for: style, color: mark.color, size: mark.width.textSize * layout.scale)
        let field = NSTextField(string: string)
        field.isBordered = false
        field.drawsBackground = style == .pill || style == .softPill
        var fill = mark.color
        if style == .softPill { fill.a = 0.15 }
        field.backgroundColor = fill.nsColor
        field.focusRingType = .none
        field.font = attributes[.font] as? NSFont
        field.textColor = attributes[.foregroundColor] as? NSColor
        field.usesSingleLineMode = false
        field.cell?.wraps = false
        field.cell?.isScrollable = true
        field.delegate = self
        let pad = style.padding
        let viewOrigin = layout.toView(CGPoint(x: origin.x + pad.width, y: origin.y + pad.height))
        field.frame = CGRect(x: viewOrigin.x, y: viewOrigin.y, width: max(80, layout.toView(MarkRenderer.textBounds(mark)).width + 40),
                             height: (field.font?.pointSize ?? 18) * 1.4)
        addSubview(field)
        textField = field
        fitField()
        model.editingText = mark.id
        window?.makeFirstResponder(field)
    }

    /// The field grows with what is typed: as wide as its longest line, one line taller for each Shift Return (stress
    /// test: it stayed one line high).
    fileprivate func fitField() {
        guard let field = textField, let font = field.font else { return }
        let string = field.currentEditor()?.string ?? field.stringValue
        let width = (string as NSString).size(withAttributes: [.font: font]).width
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        field.frame.size = CGSize(width: max(80, width + 40),
                                  height: max(font.pointSize * 1.4,
                                              CGFloat(MarkText.lineCount(string)) * lineHeight + font.pointSize * 0.4))
    }
}

extension AnnotateCanvasView: NSTextFieldDelegate {
    /// Return and Escape end editing; Shift Return inserts a new line (spec "Marks", Text).
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
                fitField()
            } else {
                endTextEditing()
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            endTextEditing()
            return true
        default:
            return false
        }
    }

    func controlTextDidChange(_ obj: Notification) {
        fitField()
    }
}
