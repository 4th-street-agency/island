import AppKit
import SwiftUI
import UniformTypeIdentifiers
import IslandCore

/// What the drop targets accept: the same kinds the tray keeps.
private let droppableTypes: [UTType] = [.fileURL, .url, .image, .utf8PlainText]

/// One half of a drop: a rounded tile that lights up in its tint while something hovers over it.
struct DropTargetTile: View {
    let symbol: String
    let title: String
    let detail: String?
    let tint: Color
    let isTargeted: Bool
    /// Tighter spacing for the short drop zone shape.
    var compact = false
    /// Concentric with the island corners the tile faces (`IslandMetrics.dropZoneTileRadii`, `panelCardRadius`).
    var radii = IslandCorners(top: 14, bottom: 14)

    var body: some View {
        let tile = UnevenRoundedRectangle(topLeadingRadius: radii.top, bottomLeadingRadius: radii.bottom,
                                          bottomTrailingRadius: radii.bottom, topTrailingRadius: radii.top,
                                          style: .continuous)
        VStack(spacing: compact ? 3 : 6) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
                .frame(height: 22) // symbols differ in height; a fixed slot keeps the titles level across tiles
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
            if let detail {
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tile.fill(.white.opacity(isTargeted ? 0.12 : 0.06)))
        .overlay(tile.strokeBorder(tint.opacity(isTargeted ? 0.6 : 0), lineWidth: 1))
        .scaleEffect(isTargeted ? 1.04 : 1)
        .animation((isTargeted ? IslandMotion.hoverIn : IslandMotion.hoverOut).animation, value: isTargeted)
    }
}

/// Drop here to open the AirDrop picker with what was dropped.
struct AirDropDropTarget: View {
    @ObservedObject var tray: TrayFeature
    let compact: Bool
    let radii: IslandCorners
    @State private var targeted = false

    static let tint = Color(hex: "#64D2FF") ?? .blue
    static let symbol = NSImage(systemSymbolName: "airdrop", accessibilityDescription: nil) != nil
        ? "airdrop" : "dot.radiowaves.left.and.right"

    var body: some View {
        DropTargetTile(symbol: Self.symbol, title: "AirDrop", detail: "Drop to send", tint: Self.tint,
                       isTargeted: targeted, compact: compact, radii: radii)
            .onDrop(of: droppableTypes, isTargeted: $targeted) { providers in
                tray.airDrop(providers)
            }
    }
}

/// Drop here to keep it in the tray.
struct TrayDropTarget: View {
    @ObservedObject var tray: TrayFeature
    let compact: Bool
    let radii: IslandCorners
    @State private var targeted = false

    var body: some View {
        DropTargetTile(symbol: "tray.and.arrow.down.fill", title: "Keep in tray", detail: "Drop to save", tint: .white,
                       isTargeted: targeted, compact: compact, radii: radii)
            .onDrop(of: droppableTypes, isTargeted: $targeted) { providers in
                tray.accept(providers)
            }
    }
}

/// The island while something is being dragged toward it: AirDrop on the left, Keep in tray on the right.
struct DropZoneView: View {
    @ObservedObject var model: AppModel
    @Environment(\.islandMetrics) private var islandMetrics

    var body: some View {
        // Each island's own style: a floating island beside a notched one keeps its own tile corners.
        let radii = (islandMetrics ?? model.metrics).dropZoneTileRadii
        HStack(spacing: 8) {
            AirDropDropTarget(tray: model.tray, compact: true, radii: radii)
            TrayDropTarget(tray: model.tray, compact: true, radii: radii)
        }
        .padding(IslandMetrics.dropZoneInset)
    }
}
