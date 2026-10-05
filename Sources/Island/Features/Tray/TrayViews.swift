import QuickLookThumbnailing
import SwiftUI
import IslandCore

@MainActor
final class ThumbnailCache: ObservableObject {
    @Published private(set) var images: [UUID: NSImage] = [:]
    private var pending = Set<UUID>()

    func thumbnail(for item: TrayItem, url: URL?) -> NSImage? {
        if let image = images[item.id] { return image }
        guard let url, !pending.contains(item.id) else { return nil }
        pending.insert(item.id)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 128, height: 128), scale: 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            let image = representation?.nsImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.pending.remove(item.id)
                    if let image { self.images[item.id] = image }
                }
            }
        }
        return nil
    }

    /// The file changed (an edit was saved): the next request makes a new thumbnail.
    func invalidate(_ id: UUID) {
        images[id] = nil
        pending.remove(id)
    }
}

/// Two halves: an AirDrop drop target on the left, the tray itself on the right. Dragging a card onto the
/// AirDrop half sends it.
struct TrayPage: View {
    @ObservedObject var tray: TrayFeature
    @ObservedObject var downloads: DownloadsFeature

    var body: some View {
        HStack(spacing: 10) {
            // Reaches the panel's bottom-leading corner, so it takes the cards' concentric radius.
            AirDropDropTarget(tray: tray, compact: false,
                              radii: IslandCorners(top: IslandMetrics.panelCardRadius, bottom: IslandMetrics.panelCardRadius))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            Group {
                if tray.items.isEmpty && downloads.active.isEmpty {
                    EmptyPanelState(symbol: "tray", title: "The tray is empty",
                                    detail: "Drag files, images or links here to keep them.")
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(downloads.active.prefix(2)) { progress in
                            DownloadRow(progress: progress)
                        }
                        if !tray.items.isEmpty { TrayCardStrip(tray: tray) }
                        Spacer(minLength: 0)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

struct DownloadRow: View {
    let progress: DownloadProgress

    var body: some View {
        HStack(spacing: 10) {
            ProgressRing(progress: progress.fraction ?? 0.08, tint: Color(hex: "#64D2FF") ?? .blue)
                .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(progress.name).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                Text(detail).font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.55))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(.white.opacity(0.06)))
    }

    private var detail: String {
        let received = ByteText.size(progress.received)
        let of = progress.total.map { " of \(ByteText.size($0))" } ?? ""
        return "\(received)\(of) · \(ByteText.rate(progress.bytesPerSecond))"
    }
}

struct TrayCardStrip: View {
    @ObservedObject var tray: TrayFeature

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(tray.items) { item in
                    TrayCard(item: item, tray: tray, thumbnails: tray.thumbnails)
                }
            }
            .padding(.vertical, 4)
        }
    }
}

struct TrayCard: View {
    let item: TrayItem
    @ObservedObject var tray: TrayFeature
    @ObservedObject var thumbnails: ThumbnailCache
    @State private var hovering = false

    var body: some View {
        VStack(spacing: 6) {
            preview
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Text(item.name)
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 84)
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0.05)))
        .overlay(alignment: .topTrailing) {
            if hovering {
                Button { withAnimation(IslandMotion.contentOut.animation) { tray.remove(item) } } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14)).foregroundStyle(.white.opacity(0.8), .black.opacity(0.6))
                }
                .buttonStyle(PressScaleStyle())
                .offset(x: 4, y: -4)
            }
        }
        .scaleEffect(hovering ? 1.03 : 1)
        .animation((hovering ? IslandMotion.hoverIn : IslandMotion.hoverOut).animation, value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { tray.open(item) }
        .onDrag { tray.dragProvider(for: item) }
        .contextMenu {
            Button("Open") { tray.open(item) }
            if item.kind == .image, let edit = tray.onEdit { Button("Edit") { edit(item) } }
            if item.kind == .file || item.kind == .image { Button("Reveal in Finder") { tray.reveal(item) } }
            Button("AirDrop") { tray.airDrop(item) }
            Button("Copy") { tray.copy(item) }
            Divider()
            Button("Remove from Tray", role: .destructive) { tray.remove(item) }
        }
    }

    @ViewBuilder
    private var preview: some View {
        switch item.kind {
        case .file, .image:
            if let image = thumbnails.thumbnail(for: item, url: tray.store.fileURL(for: item)) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                placeholder(item.kind == .image ? "photo" : "doc.fill")
            }
        case .link:
            placeholder("link")
        case .text:
            Text(item.text ?? "")
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.8))
                .padding(6)
                .frame(width: 76, height: 76, alignment: .topLeading)
                .background(Color.white.opacity(0.08))
        }
    }

    private func placeholder(_ symbol: String) -> some View {
        ZStack {
            Color.white.opacity(0.08)
            Image(systemName: symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }
}
