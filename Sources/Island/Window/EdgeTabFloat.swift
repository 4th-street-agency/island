import AppKit
import SwiftUI
import IslandCore

/// The floating copy of the rest rail while it is dragged (rail drag, Isaac 2026-11-11): a small click through,
/// non-activating panel at the rail's level, drawing `EdgeRailRestRail` with the rings it had (rail rings design,
/// 2026-11-13). It appears over the rest rail, lifts (1.15 and a soft shadow) and follows the pointer; on a drop it
/// glides to the rail's new place on `IslandMotion.peekOpen` and settles back to its resting look, then the rail window
/// shows its own rail there and this goes away. All frames are AppKit screen points.
@MainActor
final class EdgeTabFloat {
    private let panel = IslandPanel()
    private let model: EdgeTabFloatModel
    /// Room for the lifted rail and its shadow: twice its reach, rounded up (rail rings, 2026-11-13; the fixed 64 by
    /// 128 of the 5 pt tab clipped the rail).
    private let size: CGSize
    static let shadowRadius: CGFloat = 8
    static let shadowDrop: CGFloat = 3

    /// How far the lifted tab and its shadow reach from its center: the margin that keeps them on their own screen
    /// (review of feat/rail-drag, 2026-11-11).
    static func reach(tab: CGSize) -> CGSize {
        CGSize(width: tab.width * EdgeTabPress.liftScale / 2 + shadowRadius,
               height: tab.height * EdgeTabPress.liftScale / 2 + shadowRadius + shadowDrop)
    }

    /// Over `rail` (the rest rail's frame), drawn for `side` with `rings` in a body of `restBody`. In tab mode (rail tab
    /// mode, 2026-11-17) `rail` is the 5 by 72 tab, `peek` is how far the drawn 36 wide shape is pushed past it and
    /// `tabRise` how far the tab sits under the shape's top; both are 0 with the rings on.
    init(rail: CGRect, side: EdgeSide, rings: [EdgeRailRing], restBody: CGFloat, peek: CGFloat = 0, tabRise: CGFloat = 0,
         sharing: NSWindow.SharingType) {
        let reach = Self.reach(tab: rail.size)
        size = CGSize(width: (2 * reach.width).rounded(.up), height: (2 * reach.height).rounded(.up))
        model = EdgeTabFloatModel(railSize: rail.size, side: side, rings: rings, restBody: restBody, peek: peek,
                                  tabRise: tabRise)
        panel.ignoresMouseEvents = true
        panel.sharingType = sharing
        let host = NSHostingView(rootView: EdgeTabFloatView(model: model))
        // The panel's frame is set here, never by the view's size.
        host.sizingOptions = []
        panel.contentView = host
        panel.setFrame(frame(centeredOn: CGPoint(x: rail.midX, y: rail.midY)), display: true)
        panel.orderFrontRegardless()
    }

    private func frame(centeredOn p: CGPoint) -> NSRect {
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
        panel.setFrame(frame(centeredOn: pointer), display: false)
        setOffsetPlainly(CGSize(width: from.x - pointer.x, height: pointer.y - from.y))
        withAnimation(IslandMotion.hoverIn.animation) {
            model.offset = .zero
            model.lifted = true
        }
    }

    /// Keeps the lifted tab under the pointer, drawn for the side it would land on.
    func follow(_ pointer: CGPoint, side: EdgeSide) {
        panel.setFrameOrigin(NSPoint(x: pointer.x - size.width / 2, y: pointer.y - size.height / 2))
        if model.side != side { withAnimation(IslandMotion.peekOpen.animation) { model.side = side } }
    }

    /// Glides to `target` (the tab's frame in its new place) on `peekOpen`, setting down as it goes, and calls `done`
    /// once the spring has settled. The panel grows to cover the whole way first so the glide is SwiftUI's spring.
    func snap(to target: CGRect, side: EdgeSide, done: @escaping @MainActor () -> Void) {
        let from = tabCenter
        let to = CGPoint(x: target.midX, y: target.midY)
        let span = frame(centeredOn: from).union(frame(centeredOn: to))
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
    let railSize: CGSize
    /// The rings and rest body as the rail had them when lifted.
    let rings: [EdgeRailRing]
    let restBody: CGFloat
    /// Tab mode: how far the shape is pushed past the tab, and how far the tab sits under the shape's top (both 0 with
    /// the rings on).
    let peek: CGFloat
    let tabRise: CGFloat
    @Published var side: EdgeSide
    @Published var lifted = false
    /// The tab's center from the panel's center, SwiftUI's y down.
    @Published var offset: CGSize = .zero

    init(railSize: CGSize, side: EdgeSide, rings: [EdgeRailRing], restBody: CGFloat, peek: CGFloat = 0,
         tabRise: CGFloat = 0) {
        self.railSize = railSize
        self.peek = peek
        self.tabRise = tabRise
        self.rings = rings
        self.restBody = restBody
        self.side = side
    }
}

private struct EdgeTabFloatView: View {
    @ObservedObject var model: EdgeTabFloatModel

    /// The rest rail. In tab mode the right edge tab is drawn: the whole 36 wide shape lifted by `tabRise` and clipped
    /// to the tab's own frame, so its inner 5 pt look as the resting tab does. The left edge tab is that same slice
    /// mirrored, so the side flips the clipped tab as one piece (rail tab mode polish, 2026-11-17): flipping the shape
    /// inside the clip while it slid `peek` across showed a flat black bar mid-flip.
    @ViewBuilder
    private var rail: some View {
        if model.peek > 0 {
            EdgeRailRestRail(rings: model.rings, restBody: model.restBody, side: .right)
                .offset(y: -model.tabRise)
                .frame(width: model.railSize.width, height: model.railSize.height, alignment: .topLeading)
                .clipped()
                .scaleEffect(x: model.side == .left ? -1 : 1, y: 1)
        } else {
            EdgeRailRestRail(rings: model.rings, restBody: model.restBody, side: model.side)
                .frame(width: model.railSize.width, height: model.railSize.height, alignment: .topLeading)
        }
    }

    var body: some View {
        let scale = model.lifted ? EdgeTabPress.liftScale : 1
        // The side flips the shape inside, not the rings, so their values stay readable while it turns over.
        rail
            // One shadow for the whole rail, not one per ring and value.
            .compositingGroup()
            .scaleEffect(scale)
            .shadow(color: .black.opacity(model.lifted ? 0.45 : 0), radius: model.lifted ? EdgeTabFloat.shadowRadius : 0,
                    y: model.lifted ? EdgeTabFloat.shadowDrop : 0)
            .offset(model.offset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
