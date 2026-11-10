import SwiftUI
import IslandCore

/// The rail window's content. At rest it draws only the handle: black with a 1 pt outline at 16% white and the left
/// corners rounded 2.5 (Edge Rail spec, 2026-11-10). Everything is placed in window local, top left origin points.
struct EdgeRailView: View {
    @ObservedObject var model: EdgeRailModel

    var body: some View {
        let handle = model.metrics.handle
        ZStack(alignment: .topLeading) {
            UnevenRoundedRectangle(topLeadingRadius: 2.5, bottomLeadingRadius: 2.5, bottomTrailingRadius: 0,
                                   topTrailingRadius: 0, style: .continuous)
                .fill(Color.black)
                .overlay(
                    UnevenRoundedRectangle(topLeadingRadius: 2.5, bottomLeadingRadius: 2.5, bottomTrailingRadius: 0,
                                           topTrailingRadius: 0, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
                .frame(width: handle.width, height: handle.height)
                .offset(x: handle.minX, y: handle.minY)
        }
        .frame(width: EdgeRailMetrics.width, height: model.metrics.height, alignment: .topLeading)
    }
}
