import AppKit
import IslandCore
import SwiftUI

/// The ring of tools at the pointer (Isaac 2026-12-21: "use apple pencil 'squeeze' menu as inspo"). Never recorded: it
/// has no recording identifier, and its window is left out of every capture. A non-activating panel, so it takes the
/// keyboard while the app in front stays there.
final class MarkupRingWindow: NSPanel {
    var onChoose: (MarkupRingItem) -> Void = { _ in }
    var onEscape: () -> Void = {}
    var onUndo: () -> Void = {}
    var onLostKey: () -> Void = {}
    /// A click in the ring's hollow middle: closes it without choosing, as a click outside does.
    var onClose: () -> Void = {}

    /// How far the plate behind the buttons reaches past them.
    static let plateMargin: CGFloat = 6
    /// Room for the plate, and for the little the opening spring overshoots.
    static let side = 2 * (MarkupRing.extent + plateMargin) + 12

    private let model = MarkupRingModel()
    private var keyMonitor: Any?
    /// Up on every show and dismiss: a close animation that ends after the ring was opened again leaves it on screen.
    private var generation = 0
    private var takesKeyboard = false
    /// See `LiveMarksWindow.hasKeyboard`.
    private(set) var hasKeyboard = false

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Self.side, height: Self.side),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        sharingType = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // As for the marks window: the edge rail and the island follow the pointer by the moves Island receives.
        acceptsMouseMovedEvents = true
        // The tooltips name each button's key; Island is not the active app while the ring is open.
        allowsToolTipsWhenApplicationIsInactive = true
        let view = MarkupRingView(model: model, onChoose: { [weak self] in self?.onChoose($0) },
                                  onClose: { [weak self] in self?.onClose() })
        let host = FirstMouseHostingView(rootView: view)
        // The panel's size is set here, never by the view's.
        host.sizingOptions = []
        contentView = host
    }

    override var canBecomeKey: Bool { takesKeyboard }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        hasKeyboard = true
    }

    override func resignKey() {
        hasKeyboard = false
        super.resignKey()
        onLostKey()
    }

    /// `center` is in AppKit screen points, from `MarkupRing.center`.
    func show(center: CGPoint, session: LiveMarkupSession) {
        generation += 1
        model.hovered = nil
        update(session)
        setFrame(CGRect(x: center.x - Self.side / 2, y: center.y - Self.side / 2, width: Self.side, height: Self.side),
                 display: false)
        contentView?.layoutSubtreeIfNeeded()
        ignoresMouseEvents = false
        takesKeyboard = true
        makeKeyAndOrderFront(nil)
        watchKeys()
        withAnimation(IslandMotion.peekOpen.animation) { model.isOpen = true }
    }

    func update(_ session: LiveMarkupSession) {
        model.tool = session.tool
        model.colorIndex = session.colorIndex
        model.keep = session.keep
    }

    /// Clicks and keys go through at once; only the picture takes the close animation.
    func dismiss() {
        guard takesKeyboard else { return }
        generation += 1
        let dismissed = generation
        letGo()
        if hasKeyboard {
            // Hands the keyboard back to the app in front (see `LiveMarksWindow.giveKeyboardBack`).
            orderOut(nil)
            orderFrontRegardless()
        }
        withAnimation(IslandMotion.peekClose.animation) { model.isOpen = false }
        let settle = ReduceMotion.isOn ? IslandMotion.reducedMotionDuration : IslandMotion.peekClose.settleTime
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == dismissed else { return }
                self.orderOut(nil)
            }
        }
    }

    /// The recording ended: gone at once.
    func tearDown() {
        generation += 1
        letGo()
        onLostKey = {}
        orderOut(nil)
        close()
    }

    private func letGo() {
        takesKeyboard = false
        ignoresMouseEvents = true
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
    }

    private func watchKeys() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let passes = MainActor.assumeIsolated { () -> Bool in
                guard let self, event.window === self else { return true }
                return !self.takes(event)
            }
            return passes ? event : nil
        }
    }

    /// Whether the ring used or swallowed the key. Esc normally arrives as a hotkey (`HotkeyCenter.setEscape`).
    private func takes(_ event: NSEvent) -> Bool {
        // Only an open ring watches keys; what it returns to makes no difference to them.
        switch event.markupKey(in: .ring(returnsToDrawing: false)) {
        case .choose(let item): onChoose(item)
        case .escape: onEscape()
        case .undo: onUndo()
        case .ignore: break
        case .passThrough: return false
        }
        return true
    }
}

/// The dark plate under the ring and its label (`MarkupHintView`): reads over any content, with a light edge that keeps
/// it off dark windows.
enum MarkupPlate {
    static let fill = Color(white: 0.11).opacity(0.94)
    static let edge = Color.white.opacity(0.26)
}

@MainActor
final class MarkupRingModel: ObservableObject {
    @Published var isOpen = false
    @Published var tool = MarkTool.arrow
    @Published var colorIndex = 0
    @Published var keep = false
    /// Here rather than in the button: a ring closed under the pointer never hears it leave, and opened again with that
    /// button still lit.
    @Published var hovered: MarkupRingItem?
}

struct MarkupRingView: View {
    @ObservedObject var model: MarkupRingModel
    let onChoose: (MarkupRingItem) -> Void
    let onClose: () -> Void

    var body: some View {
        ZStack {
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture(perform: onClose)
                .accessibilityHidden(true)
            plate
            ForEach(Array(MarkupRing.items.enumerated()), id: \.element) { index, item in
                let offset = MarkupRing.offset(of: index)
                MarkupRingButton(item: item, isChosen: isChosen(item),
                                 isHovered: model.hovered == item) { onChoose(item) }
                    .onHover { inside in
                        if inside { model.hovered = item } else if model.hovered == item { model.hovered = nil }
                    }
                    // AppKit's y runs up, SwiftUI's down.
                    .offset(x: offset.dx, y: -offset.dy)
            }
        }
        .frame(width: MarkupRingWindow.side, height: MarkupRingWindow.side)
        .scaleEffect(model.isOpen ? 1 : 0.6)
        .opacity(model.isOpen ? 1 : 0)
        .environment(\.colorScheme, .dark)
    }

    /// A click that misses a button lands here and does nothing.
    private var plate: some View {
        let width = MarkupRing.buttonSize + 2 * MarkupRingWindow.plateMargin
        let outer = 2 * (MarkupRing.extent + MarkupRingWindow.plateMargin)
        return Circle()
            .strokeBorder(MarkupPlate.fill, lineWidth: width)
            .overlay(Circle().strokeBorder(MarkupPlate.edge, lineWidth: 1))
            .overlay(Circle().inset(by: width).stroke(MarkupPlate.edge, lineWidth: 1))
            .frame(width: outer, height: outer)
            .contentShape(PlateShape(width: width), eoFill: true)
            .onTapGesture {}
            .accessibilityHidden(true)
    }

    /// The plate without its hollow middle, for clicks.
    private struct PlateShape: Shape {
        let width: CGFloat

        func path(in rect: CGRect) -> Path {
            var path = Path(ellipseIn: rect)
            path.addEllipse(in: rect.insetBy(dx: width, dy: width))
            return path
        }
    }

    private func isChosen(_ item: MarkupRingItem) -> Bool {
        switch item {
        case .tool(let tool): return tool == model.tool
        case .color(let index): return index == model.colorIndex
        case .keep: return model.keep
        case .clear: return false
        }
    }
}

private struct MarkupRingButton: View {
    let item: MarkupRingItem
    let isChosen: Bool
    let isHovered: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            icon
                .frame(width: MarkupRing.buttonSize, height: MarkupRing.buttonSize)
                .background(Circle().fill(Color.white.opacity(isHovered ? 0.2 : 0)))
                .overlay {
                    if isChosen { Circle().strokeBorder(Color.white.opacity(0.95), lineWidth: 2).padding(3) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .help("\(item.title) (\(item.keyLabel))")
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    /// With its key, which works while drawing too: small under a symbol, dark on a colour's dot (Isaac 2026-12-28).
    @ViewBuilder private var icon: some View {
        switch item {
        case .tool(let tool): symbol(tool.symbol)
        case .color(let index):
            Circle().fill(Color(nsColor: MarkupRing.colors[index].nsColor)).frame(width: 24, height: 24)
                .overlay {
                    Text(item.keyLabel)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(.black)
                }
        case .keep: symbol(isChosen ? "pin.fill" : "pin")
        case .clear: symbol("trash")
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white)
            .offset(y: -5)
            .overlay {
                Text(item.keyLabel)
                    .font(.system(size: 9, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.75))
                    .fixedSize()
                    .offset(y: 10)
            }
    }
}
