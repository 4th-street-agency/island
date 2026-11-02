import SwiftUI
import IslandCore

/// The capture card in the island (spec "The capture card"): thumbnail, title, detail and five round buttons, no
/// labels. The thumbnail drags the PNG out to any app.
struct CaptureCardView: View {
    @ObservedObject var capture: CaptureFeature
    @State private var hovering = false

    var body: some View {
        if let card = capture.card {
            CaptureCardBody(title: card.title, detail: card.detail, thumbnail: card.thumbnail,
                            saved: card.savedURL != nil, saving: card.saving,
                            videoURL: card.isRecording ? capture.fileURL(for: card) : nil,
                            actions: actions(for: card),
                            drag: capture.dragProvider)
                .overlay(alignment: .topTrailing) {
                    if hovering {
                        Button(action: capture.dismissCard) {
                            Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 18, height: 18).background(Circle().fill(Color.white.opacity(0.18)))
                        }
                        .buttonStyle(.plain)
                        .help("Close")
                        .padding(8)
                    }
                }
                .onHover { hovering = $0 }
        }
    }

    private func actions(for card: CaptureFeature.Card) -> CaptureCardActions {
        let pin: (() -> Void)? = card.isRecording ? nil : { capture.pin() }
        return CaptureCardActions(copy: { capture.copy() }, save: { capture.save() }, pin: pin,
                                  open: { capture.edit() }, delete: { capture.delete() }, isRecording: card.isRecording)
    }
}

struct CaptureCardActions {
    var copy: () -> Void
    var save: () -> Void
    /// nil until pins exist (Task 10).
    var pin: (() -> Void)?
    var open: () -> Void
    var delete: () -> Void
    /// A screen recording: Open (QuickTime) in place of Edit, and no Pin.
    var isRecording = false
}

/// The card's layout, also drawn by the Capture settings preview with a sample image.
struct CaptureCardBody: View {
    /// The thumbnail's box, in points; thumbnails are decoded at this size (stress test item 3).
    static let thumbnailSize = CGSize(width: 150, height: 96)

    let title: String
    let detail: String
    let thumbnail: NSImage?
    let saved: Bool
    /// The save is copying the file: the Save button shows a spinner.
    var saving = false
    /// A recording plays here, muted and looping, in place of the thumbnail.
    var videoURL: URL? = nil
    let actions: CaptureCardActions
    var drag: (() -> NSItemProvider)? = nil

    var body: some View {
        HStack(spacing: 12) {
            thumbnailView
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(detail).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(1).padding(.top, 2)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    CardButton(symbol: "doc.on.doc", help: "Copy", action: actions.copy)
                    CardButton(symbol: saved ? "folder" : "square.and.arrow.down",
                               help: saving ? "Saving" : (saved ? "Show in Finder" : "Save"), busy: saving,
                               action: actions.save)
                    if let pin = actions.pin { CardButton(symbol: "pin", help: "Pin", action: pin) }
                    CardButton(symbol: actions.isRecording ? "play.circle" : "pencil.tip.crop.circle",
                               help: actions.isRecording ? "Open" : "Edit", action: actions.open)
                    CardButton(symbol: "trash", help: "Delete", action: actions.delete)
                }
            }
            .frame(height: 96)
            Spacer(minLength: 0)
        }
        .padding(14)
    }

    @ViewBuilder private var thumbnailView: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let image = Group {
            if let videoURL {
                LoopingVideoView(url: videoURL)
            } else if let thumbnail {
                Image(nsImage: thumbnail).resizable().aspectRatio(contentMode: .fit)
            } else {
                Color.white.opacity(0.08)
            }
        }
        .frame(width: Self.thumbnailSize.width, height: Self.thumbnailSize.height)
        .clipShape(shape)
        if let drag {
            image.onDrag(drag)
        } else {
            image
        }
    }
}

private struct CardButton: View {
    let symbol: String
    let help: String
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if busy {
                    ProgressView().controlSize(.mini).tint(.white)
                } else {
                    Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                }
            }
            .frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .help(help)
    }
}
