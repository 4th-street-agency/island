import SwiftUI
import IslandCore

/// One chip on the edge (Edge Rail step 3, 2026-11-11, look from the prototype's `.chip`): a black full pill with the tab's
/// hairline, inset 10 pt from the edge on the rail's column (Isaac 2026-11-11, after the flush gumdrop shape), holding
/// the activity's progress ring or its symbol in its tint and, under it, the short value in 10.5 pt monospaced digits.
/// The ring is the child circle's own (`ProgressRing`, `ChildGlyph.ringWidth`).
struct EdgeChipView: View {
    let chip: EdgeChip
    @Environment(\.colorSchemeContrast) private var contrast

    private var tint: Color { chip.tintHex.flatMap { Color(hex: $0) } ?? .white }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: EdgeRailMetrics.chipWidth / 2, style: .continuous)
        VStack(spacing: 3) {
            glyph
            if let value = chip.value {
                Text(value)
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
        }
        .frame(width: EdgeRailMetrics.chipWidth)
        .frame(maxHeight: .infinity)
        .background(shape.fill(Color.black))
        .overlay(shape.strokeBorder(EdgeRailInk.tabOutline(contrast), lineWidth: EdgeRailInk.tabOutlineWidth(contrast)))
        // The button around it (`EdgeChipLayer`) carries the label.
        .accessibilityHidden(true)
    }

    /// The ring when the activity has progress (with its symbol inside when there is no value under it), else the symbol.
    @ViewBuilder
    private var glyph: some View {
        if let progress = chip.progress {
            ProgressRing(progress: progress, tint: tint, lineWidth: ChildGlyph.ringWidth)
                .frame(width: 22, height: 22)
                .overlay {
                    if chip.value == nil, let symbol = chip.symbol {
                        Image(systemName: symbol).font(.system(size: 10, weight: .semibold)).foregroundStyle(tint)
                    }
                }
        } else if let symbol = chip.symbol {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(tint)
        }
    }
}
