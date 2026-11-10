import AppKit
import SwiftUI
import IslandCore

/// The rail window on one right edge display (Edge Rail step 2, 2026-11-10): 380 wide, as tall as the visible frame,
/// flush right. At rest it draws the handle and ignores the mouse; hover opening, the cards and the keyboard are
/// added by the tasks after this one. Kept by display ID by `IslandWindowManager`.
@MainActor
final class EdgeRailController {
    let displayID: CGDirectDisplayID
    let panel = IslandPanel()
    private let model: AppModel
    private let railModel: EdgeRailModel

    init(model: AppModel, displayID: CGDirectDisplayID) {
        self.model = model
        self.displayID = displayID
        let tools = Self.tools(for: model)
        railModel = EdgeRailModel(tools: tools, metrics: EdgeRailMetrics(height: 0, toolCount: tools.count))
        let host = FirstMouseHostingView(rootView: EdgeRailView(model: railModel))
        host.frame = NSRect(x: 0, y: 0, width: EdgeRailMetrics.width, height: 0)
        panel.contentView = host
        panel.ignoresMouseEvents = true
        panel.orderFrontRegardless()
    }

    private static func tools(for model: AppModel) -> [EdgeRailTool] {
        EdgeRailTool.visible(hiddenTabs: model.machine.hiddenTabs, captureEnabled: model.enabledFeatures.contains(.capture))
    }

    /// Places the window flush right on `screen`'s visible frame and refreshes the tools and the frames.
    func reposition(on screen: NSScreen) {
        let visible = screen.visibleFrame
        let frame = NSRect(x: visible.maxX - EdgeRailMetrics.width, y: visible.minY,
                           width: EdgeRailMetrics.width, height: visible.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        let tools = Self.tools(for: model)
        if railModel.state.tools != tools { railModel.state.tools = tools }
        let metrics = EdgeRailMetrics(height: visible.height, toolCount: tools.count, anchor: railModel.metrics.anchor)
        if railModel.metrics != metrics { railModel.metrics = metrics }
    }

    func applySharing() {
        let sharing: NSWindow.SharingType = Prefs.bool(.hideFromScreenCapture) ? .none : .readOnly
        if panel.sharingType != sharing { panel.sharingType = sharing }
    }

    /// Opens the card for `tool`; added with the hover work.
    func open(_ tool: EdgeRailTool) {
        railModel.state.handle(.open(tool))
    }

    /// Ends the window, for a display that went away or changed placement.
    func close() {
        panel.orderOut(nil)
        panel.close()
    }
}
