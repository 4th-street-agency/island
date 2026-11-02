import AppKit
import IslandCore

/// One editor's state. The canvas draws from it and calls its actions; the bars bind to it.
@MainActor
final class AnnotateModel: ObservableObject {
    let item: TrayItem
    let image: CGImage
    let imageScale: CGFloat
    let effects = EffectCache()

    @Published private(set) var history: MarkHistory<MarkDocument>
    /// Opens on the last tool picked in any editor (Isaac 2026-10-07).
    @Published var tool: MarkTool = MarkTool.remembered(Prefs.string(.annotateLastTool))
    @Published private(set) var selection: UUID?
    /// nil fits the window; otherwise 0.25 to 4.
    @Published var zoom: CGFloat?
    @Published private(set) var cropDraft: CGRect?
    @Published var editingText: UUID?
    /// Done is rendering and writing off the main thread: the button reads Saving and a second press waits.
    @Published var isSaving = false
    /// Each tool's last colour, width and styles, shared by every editor and kept across launches.
    @Published private var styles = MarkToolStyle.restore(Prefs.string(.annotateStyles))
    private let saved: MarkDocument

    /// Set by the canvas: ends text editing, committing what was typed (final review C-1).
    var commitPendingEdits: () -> Void = {}
    var onDone: () -> Void = {}
    var onCopy: () -> Void = {}
    var onClose: () -> Void = {}

    init(item: TrayItem, image: CGImage, imageScale: CGFloat, document: MarkDocument) {
        self.item = item
        self.image = image
        self.imageScale = imageScale
        history = MarkHistory(document)
        saved = MarkDocument(imageSize: document.imageSize)
    }

    var document: MarkDocument { history.current }
    var hasChanges: Bool { document != saved }
    var cropping: Bool { cropDraft != nil }

    func style(for tool: MarkTool) -> MarkToolStyle { styles[tool] ?? MarkToolStyle() }

    /// The tool whose options the bar shows: the selected mark's, else the active tool.
    var optionsTool: MarkTool {
        guard let id = selection, let mark = document.mark(id: id) else { return tool }
        return Self.tool(for: mark)
    }

    static func tool(for mark: Mark) -> MarkTool {
        switch mark.shape {
        case .arrow: return .arrow
        case .rectangle(_, let filled): return filled ? .filledRectangle : .rectangle
        case .ellipse: return .ellipse
        case .line: return .line
        case .pencil: return .pencil
        case .highlighter: return .highlighter
        case .text: return .text
        case .counter: return .counter
        case .spotlight: return .spotlight
        case .blur: return .blur
        case .pixelate: return .pixelate
        }
    }

    // MARK: Styles (also restyle the selected mark)

    func setColor(_ color: MarkColor) { updateStyle { $0.color = color } restyle: { $0.color = color } }
    func setWidth(_ width: MarkWidth) { updateStyle { $0.width = width } restyle: { $0.width = width } }

    func setArrowStyle(_ arrow: ArrowStyle) {
        updateStyle { $0.arrow = arrow } restyle: { mark in
            guard case .arrow(let start, let end, let bend, _) = mark.shape else { return }
            let curve = arrow == .curved ? (bend ?? MarkGeometry.defaultBend(start: start, end: end)) : nil
            mark.shape = .arrow(start: start, end: end, bend: curve, style: arrow)
        }
    }

    func setTextStyle(_ text: TextStyle) {
        updateStyle { $0.text = text } restyle: { mark in
            guard case .text(let origin, let string, _) = mark.shape else { return }
            mark.shape = .text(origin: origin, string: string, style: text)
        }
    }

    private func updateStyle(_ change: (inout MarkToolStyle) -> Void, restyle: (inout Mark) -> Void) {
        commitPendingEdits()
        let target = optionsTool
        var style = style(for: target)
        change(&style)
        styles[target] = style
        // Only this tool's entry is written, so two editors open at once never undo each other's picks.
        var stored = MarkToolStyle.restore(Prefs.string(.annotateStyles))
        stored[target] = style
        Prefs.set(MarkToolStyle.store(stored), .annotateStyles)
        guard let id = selection, var mark = document.mark(id: id) else { return }
        restyle(&mark)
        var next = document
        next.replace(mark)
        commit(next, select: id)
    }

    // MARK: Changes

    /// A finished change: one undo step.
    func commit(_ next: MarkDocument, select id: UUID?) {
        history.commit(next)
        selection = id
    }

    func select(_ id: UUID?) {
        selection = id
    }

    func deleteSelection() {
        guard let id = selection else { return }
        var next = document
        next.remove(id: id)
        commit(next, select: nil)
    }

    func nudge(dx: CGFloat, dy: CGFloat) {
        guard let id = selection, let mark = document.mark(id: id) else { return }
        var next = document
        next.replace(MarkGeometry.moved(mark, by: CGVector(dx: dx, dy: dy)))
        commit(next, select: id)
    }

    func undo() {
        commitPendingEdits()
        history.undo()
        if let id = selection, document.mark(id: id) == nil { selection = nil }
    }

    func redo() {
        commitPendingEdits()
        history.redo()
        if let id = selection, document.mark(id: id) == nil { selection = nil }
    }

    /// `remember` is false for Escape's step back to Select, which is not a pick.
    func choose(_ next: MarkTool, remember: Bool = true) {
        if remember && next.isRemembered { Prefs.set(next.rawValue, .annotateLastTool) }
        commitPendingEdits()
        if cropping { cancelCrop() }
        if next == .crop && tool == .crop { return }
        tool = next
        selection = nil
        if next == .crop { beginCrop() }
    }

    // MARK: Crop

    func beginCrop() {
        cropDraft = document.canvasRect
    }

    func updateCropDraft(_ rect: CGRect) {
        cropDraft = rect
    }

    func applyCrop() {
        commitPendingEdits()
        guard let draft = cropDraft else { return }
        var next = document
        let full = CGRect(origin: .zero, size: document.imageSize)
        let applied = draft == full ? next.setCrop(nil) : next.setCrop(draft)
        cropDraft = nil
        tool = .pointer
        if applied { commit(next, select: nil) }
    }

    func cancelCrop() {
        cropDraft = nil
        tool = .pointer
    }

    // MARK: Zoom

    static let zoomSteps: [CGFloat] = stride(from: 0.25, through: 4, by: 0.25).map { $0 }

    func zoomIn(from current: CGFloat) {
        zoom = Self.zoomSteps.first { $0 > current + 0.001 } ?? 4
    }

    func zoomOut(from current: CGFloat) {
        zoom = Self.zoomSteps.last { $0 < current - 0.001 } ?? 0.25
    }

    func zoomToFit() {
        zoom = nil
    }
}
