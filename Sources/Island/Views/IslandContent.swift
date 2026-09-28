import SwiftUI
import IslandCore

struct IslandContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let size = model.metrics.size(for: model.shapeKind)
        ZStack(alignment: .top) {
            switch model.shapeKind {
            case .expanded:
                ExpandedPanel(model: model)
            case .peek:
                if model.machine.isDragging {
                    DropHintView()
                } else if let activity = model.primary {
                    PeekView(activity: activity, model: model)
                }
            case .compact, .compactWide:
                if let activity = model.primary {
                    CompactActivityView(activity: activity, model: model)
                }
            case .idle:
                IdleView(model: model)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .id(model.contentKey)
        .transition(.islandContent(height: min(size.height, 44)))
    }
}

struct IdleView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack {
            Spacer()
            if model.agentsWorking {
                Circle().fill(Color.islandGreen).frame(width: 5, height: 5).padding(.trailing, 10)
            }
        }
        .frame(maxHeight: .infinity)
    }
}

struct DropHintView: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Text("Drop to keep it in the tray")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
