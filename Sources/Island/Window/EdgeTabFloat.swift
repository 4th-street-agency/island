import AppKit
import SwiftUI
import IslandCore

/// The floating copy of the rail's tab while it is dragged (rail drag, Isaac 2026-11-11): a small click through,
/// non-activating panel at the rail's level. It appears over the tab, lifts (1.15 and a soft shadow) and follows the
/// pointer; on a drop it glides to the tab's new place on `IslandMotion.peekOpen` and settles back to its resting
/// look, then the rail window shows its own tab there and this goes away. All frames are AppKit screen points.
@MainActor
final class EdgeTabFloat {
    private let panel = IslandPanel()
    private let model: EdgeTabFloatModel
    /// Room for the lifted tab and its shadow.
    private static let size = CGSize(width: 64, height: 128)
    static let shadowRadius: CGFloat = 8
    static let shadowDrop: CGFloat = 3

    /// How far the lifted tab and its shadow reach from its center: the margin that keeps them on their own screen
    /// (review of feat/rail-drag, 2026-11-11).
    static func reach(tab: CGSize) -> CGSize {
        CGSize(width: tab.width * EdgeTabPress.liftScale / 2 + shadowRadius,
               height: tab.height * EdgeTabPress.liftScale / 2 + shadowRadius + shadowDrop)
    }

    /// Over `tab` (the resting tab's frame), drawn for `side`.
    init(tab: CGRect, side: EdgeSide, sharing: NSWindow.SharingType) {
        model = EdgeTabFloatModel(tabSize: tab.size, side: side)
        panel.ignoresMouseEvents = true
        panel.sharingType = sharing
        let host = NSHostingView(rootView: EdgeTabFloatView(model: model))
        // The panel's frame is set here, never by the view's size.
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(Self.frame(centeredOn: CGPoint(x: tab.midX, y: tab.midY)), display: true)
        panel.orderFrontRegardless()
    }

    private static func frame(centeredOn p: CGPoint) -> NSRect {
        NSRect(x: p.x - size.width / 2, y: p.y - size.height / 2, width: size.width, height: size.height)
    }

    /// Where the tab is drawn now (the model's value, so the end of a glide in flight).
    private var tabCenter: CGPoint {
        CGPoint(x: panel.frame.midX + model.offset.width, y: panel.frame.midY - model.offset.height)
    }

    private func setOffsetPlainly(_ offset: CGSize) {
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) { model.offset = offset }
    }

    /// Lifts the tab and brings it under the pointer: the panel moves at once, the tab glides there from where it was.
    func lift(to pointer: CGPoint) {
        let from = tabCenter
        panel.setFrame(Self.frame(centeredOn: pointer), display: false)
        setOffsetPlainly(CGSize(width: from.x - pointer.x, height: pointer.y - from.y))
        withAnimation(IslandMotion.hoverIn.animation) {
            model.offset = .zero
            model.lifted = true
        }
    }

    /// Keeps the lifted tab under the pointer, drawn for the side it would land on.
    func follow(_ pointer: CGPoint, side: EdgeSide) {
        panel.setFrameOrigin(NSPoint(x: pointer.x - Self.size.width / 2, y: pointer.y - Self.size.height / 2))
        if model.side != side { withAnimation(IslandMotion.peekOpen.animation) { model.side = side } }
    }

    /// Glides to `target` (the tab's frame in its new place) on `peekOpen`, setting down as it goes, and calls `done`
    /// once the spring has settled. The panel grows to cover the whole way first so the glide is SwiftUI's spring.
    func snap(to target: CGRect, side: EdgeSide, done: @escaping @MainActor () -> Void) {
        let from = tabCenter
        let to = CGPoint(x: target.midX, y: target.midY)
        let span = Self.frame(centeredOn: from).union(Self.frame(centeredOn: to))
        panel.setFrame(span, display: false)
        setOffsetPlainly(CGSize(width: from.x - span.midX, height: span.midY - from.y))
        DispatchQueue.main.async { [model] in
            MainActor.assumeIsolated {
                withAnimation(IslandMotion.peekOpen.animation) {
                    model.offset = CGSize(width: to.x - span.midX, height: span.midY - to.y)
                    model.lifted = false
                    model.side = side
                }
            }
        }
        let settle = ReduceMotion.isOn ? IslandMotion.reducedMotionDuration : IslandMotion.peekOpen.settleTime
        DispatchQueue.main.asyncAfter(deadline: .now() + settle) { MainActor.assumeIsolated { done() } }
    }

    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}

@MainActor
final class EdgeTabFloatModel: ObservableObject {
    let tabSize: CGSize
    @Published var side: EdgeSide
    @Published var lifted = false
    /// The tab's center from the panel's center, SwiftUI's y down.
    @Published var offset: CGSize = .zero

    init(tabSize: CGSize, side: EdgeSide) {
        self.tabSize = tabSize
        self.side = side
    }
}

private struct EdgeTabFloatView: View {
    @ObservedObject var model: EdgeTabFloatModel

    var body: some View {
        let scale = model.lifted ? EdgeTabPress.liftScale : 1
        // A stand-in for the rest rail until it is drawn (rail rings, 2026-11-13).
        Rectangle().fill(Color.black)
            .frame(width: model.tabSize.width, height: model.tabSize.height)
            .scaleEffect(x: (model.side == .left ? -1 : 1) * scale, y: scale)
            .shadow(color: .black.opacity(model.lifted ? 0.45 : 0), radius: model.lifted ? EdgeTabFloat.shadowRadius : 0,
                    y: model.lifted ? EdgeTabFloat.shadowDrop : 0)
            .offset(model.offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
