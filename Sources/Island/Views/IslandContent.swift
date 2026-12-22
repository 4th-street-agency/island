import SwiftUI
import IslandCore

struct IslandContent: View {
    @ObservedObject var model: AppModel
    @ObservedObject var scene: IslandScene

    var body: some View {
        let size = scene.metrics.size(for: scene.shapeKind)
        // In notch style the panel and drop zone start their content below the notch (the shape is taller by as
        // much); the capsules and the peek pill split around it in `NotchEars` instead.
        let topInset = scene.metrics.contentTopInset(for: scene.shapeKind)
        ZStack(alignment: .top) {
            switch scene.shapeKind {
            case .expanded:
                ExpandedPanel(model: model)
            case .peek:
                if let activity = scene.primary {
                    PeekView(activity: activity, model: model)
                }
            case .compact, .compactWide:
                if let activity = scene.primary {
                    CompactActivityView(activity: activity, model: model)
                }
            case .captureCard:
                if scene.primary?.id == RecordingFlow.activityID {
                    RecordingControlsView(recording: model.capture.recording)
                        .padding(.top, topInset)
                } else if scene.primary?.id == PermissionCard.activityID {
                    PermissionCardView(prompts: model.agents.prompts, agents: model.agents)
                        .padding(PermissionCardBody.islandPadding)
                        .padding(.top, topInset)
                } else {
                    CaptureCardView(capture: model.capture)
                        .padding(.top, topInset)
                }
            case .idle:
                IdleView(model: model)
            case .dropZone:
                DropZoneView(model: model)
                    .padding(.top, topInset)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .id(scene.contentKey)
        .transition(.islandContent(height: min(size.height, 44)))
    }
}

struct IdleView: View {
    @ObservedObject var model: AppModel
    @Environment(\.islandNotch) private var notch

    var body: some View {
        HStack {
            Spacer()
            // In notch style idle is exactly the notch, so the dot would sit behind the camera housing; it is left out.
            if model.agentsWorking, notch == nil {
                Circle().fill(Color.islandGreen).frame(width: 5, height: 5).padding(.trailing, 10)
            }
        }
        .frame(maxHeight: .infinity)
    }
}
