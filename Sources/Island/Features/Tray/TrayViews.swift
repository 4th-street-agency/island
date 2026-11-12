import QuickLookThumbnailing
import SwiftUI
import IslandCore

@MainActor
final class ThumbnailCache: ObservableObject {
    @Published private(set) var images: [UUID: NSImage] = [:]
    private var pending = Set<UUID>()
    /// Items Quick Look could not draw: asked once, not on every render.
    private var failed = Set<UUID>()

    func thumbnail(for item: TrayItem, url: URL?) -> NSImage? {
        if let image = images[item.id] { return image }
        guard let url, !pending.contains(item.id), !failed.contains(item.id) else { return nil }
        pending.insert(item.id)
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 128, height: 128), scale: 2,
                                                   representationTypes: .thumbnail)
        QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
            let image = representation?.nsImage
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.pending.remove(item.id)
                    if let image { self.images[item.id] = image } else { self.failed.insert(item.id) }
                }
            }
        }
        return nil
    }

    /// The file changed (an edit was saved) or the item is gone: the next request makes a new thumbnail.
    func invalidate(_ id: UUID) {
        images[id] = nil
        pending.remove(id)
        failed.remove(id)
    }
}

/// Two halves: an AirDrop drop target on the left, the tray itself on the right. Dragging a card onto the
/// AirDrop half sends it.
struct TrayPage: View {
    @ObservedObject var tray: TrayFeature
    @ObservedObject var downloads: DownloadsFeature
    @Environment(\.narrowPage) private var narrow

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // In the edge rail's card a half is 131 pt, half what the selection bar needs, so the bar spans the page
            // above both halves there (stress test 2026-11-11).
            if narrow, hasBar { bar }
            HStack(spacing: 10) {
                // Reaches the panel's bottom-leading corner, so it takes the cards' concentric radius.
                AirDropDropTarget(tray: tray, compact: false,
                                  radii: IslandCorners(top: IslandMetrics.panelCardRadius, bottom: IslandMetrics.panelCardRadius))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Group {
                    if tray.items.isEmpty && downloads.active.isEmpty && tray.removals.isEmpty {
                        EmptyPanelState(symbol: "tray", title: "The tray is empty",
                                        detail: "Drag files, images or links here to keep them.")
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            // While selecting, the bar takes the download rows' place; just after a Remove, Undo does.
                            if hasBar {
                                if !narrow { bar }
                            } else {
                                ForEach(downloads.active.prefix(2)) { progress in
                                    DownloadRow(progress: progress)
                                }
                            }
                            if !tray.items.isEmpty { TrayCardStrip(tray: tray) }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        // A click on empty space anywhere on the page clears the selection, not only within the card strip.
        .background(Color.clear.contentShape(Rectangle()).onTapGesture { tray.clearSelection() })
    }

    private var hasBar: Bool { !tray.selection.isEmpty || !tray.removals.isEmpty }

    @ViewBuilder private var bar: some View {
        if !tray.selection.isEmpty {
            SelectionBar(tray: tray)
        } else if !tray.removals.isEmpty {
            RemovalBar(tray: tray)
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
                ForEach(tray.entries) { entry in
                    switch entry {
                    case .single(let item):
                        TrayCard(item: item, tray: tray, thumbnails: tray.thumbnails)
                    case .stack(let items):
                        if tray.isOpen(entry) {
                            StackPill(count: items.count) { tray.closeStack(entry) }
                            ForEach(items) { TrayCard(item: $0, tray: tray, thumbnails: tray.thumbnails) }
                        } else {
                            StackCard(entry: entry, tray: tray, thumbnails: tray.thumbnails)
                        }
                    }
                }
            }
            .padding(.vertical, 4)
            .background(Color.clear.contentShape(Rectangle()).onTapGesture { tray.clearSelection() })
        }
    }
}

/// A tray item's picture: its thumbnail, or a symbol for links, text and missing files.
struct TrayThumbnail: View {
    let item: TrayItem
    @ObservedObject var tray: TrayFeature
    @ObservedObject var thumbnails: ThumbnailCache

    var body: some View {
        Group {
            switch item.kind {
            case .file, .image:
                if tray.isMissing(item) {
                    // Moved or deleted outside Island: a distinct look, not the loading placeholder.
                    placeholder("questionmark.folder")
                        .overlay(alignment: .bottom) {
                            Text("Missing")
                                .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Capsule().fill(Color.black.opacity(0.7)))
                                .padding(.bottom, 6)
                        }
                } else if let image = thumbnails.thumbnail(for: item, url: tray.store.fileURL(for: item)) {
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
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func placeholder(_ symbol: String) -> some View {
        ZStack {
            Color.white.opacity(0.08)
            Image(systemName: symbol).font(.system(size: 24, weight: .medium)).foregroundStyle(.white.opacity(0.6))
        }
    }
}

/// The selected look (spec "Look"): accent outline, lighter fill, check mark (a dash when a stack is partly selected).
private struct SelectionLook: ViewModifier {
    let state: TraySelectionState
    let hovering: Bool

    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(.white.opacity(state == .full ? 0.14 : (hovering ? 0.1 : 0.05))))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Color.accentColor, lineWidth: state == .none ? 0 : 2))
            .overlay(alignment: .topLeading) {
                if state != .none {
                    Image(systemName: state == .full ? "checkmark.circle.fill" : "minus.circle.fill")
                        .font(.system(size: 15)).foregroundStyle(.white, Color.accentColor)
                        .offset(x: 3, y: 3)
                        .allowsHitTesting(false)
                }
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
            TrayThumbnail(item: item, tray: tray, thumbnails: thumbnails)
            Text(item.name)
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).truncationMode(.middle)
                .frame(width: 84)
        }
        .opacity(tray.isMissing(item) ? 0.5 : 1)
        .padding(6)
        .modifier(SelectionLook(state: tray.selection.state(of: [item.id]), hovering: hovering))
        .overlay(TrayCardInteraction(
            tray: tray,
            onClick: { modifiers, count in
                if count >= 2 { tray.open(item) } else { tray.click([item.id], modifiers: modifiers) }
            },
            dragItems: { tray.dragItems(for: [item.id]) },
            menu: { cardMenu() }))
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
    }

    /// The card's right-click menu; with a multi-selection that includes it, Copy and Remove act on all of it.
    private func cardMenu() -> NSMenu {
        let menu = NSMenu()
        if tray.isMissing(item) {
            // Nothing to open, copy or send: where it was, and a way out of the tray.
            if tray.originalLocation(of: item) != nil {
                menu.addItem(CaptureMenuItem(title: "Show Original Location") { tray.showOriginalLocation(of: item) })
                menu.addItem(.separator())
            }
            addCopyAndRemove(to: menu, ids: [item.id], tray: tray, copy: false)
            return menu
        }
        if item.isImageFile, FeatureSwitch.capture.isOn, tray.onEdit != nil {
            // A screenshot opens in the editor; its default app stays one item away (Isaac 2026-11-12).
            menu.addItem(CaptureMenuItem(title: "Markup") { tray.open(item) })
            let app = tray.defaultAppName(for: item).map { "Open in \($0)" } ?? "Open in Default App"
            menu.addItem(CaptureMenuItem(title: app) { tray.open(item, inDefaultApp: true) })
        } else {
            menu.addItem(CaptureMenuItem(title: "Open") { tray.open(item) })
        }
        if item.kind == .file || item.kind == .image {
            menu.addItem(CaptureMenuItem(title: "Reveal in Finder") { tray.reveal(item) })
        }
        menu.addItem(CaptureMenuItem(title: "AirDrop") { tray.airDrop(item) })
        addCopyAndRemove(to: menu, ids: [item.id], tray: tray)
        return menu
    }
}

/// Copy, a separator and Remove for a card's menu, the same on single and stack cards: they act on the whole
/// selection when the card is fully selected, else on the card's own items (as a drag does).
@MainActor
private func addCopyAndRemove(to menu: NSMenu, ids: [UUID], tray: TrayFeature, copy: Bool = true) {
    let targets = tray.dragItems(for: ids)
    let many = targets.count > 1
    if copy {
        menu.addItem(CaptureMenuItem(title: many ? "Copy \(targets.count) Items" : "Copy") { tray.copy(items: targets) })
        menu.addItem(.separator())
    }
    menu.addItem(CaptureMenuItem(title: many ? "Remove \(targets.count) Items from Tray" : "Remove from Tray") {
        withAnimation(IslandMotion.contentOut.animation) { tray.remove(items: targets) }
    })
}

/// A stack of screenshots (spec "Stacks"): the newest on top, two fanned behind, a count, "N captures".
struct StackCard: View {
    let entry: TrayEntry
    @ObservedObject var tray: TrayFeature
    @ObservedObject var thumbnails: ThumbnailCache
    @State private var hovering = false

    var body: some View {
        let items = entry.items
        VStack(spacing: 6) {
            ZStack {
                if items.count > 2 {
                    TrayThumbnail(item: items[2], tray: tray, thumbnails: thumbnails)
                        .rotationEffect(.degrees(-7)).offset(x: -4, y: 2).opacity(0.85)
                }
                TrayThumbnail(item: items[1], tray: tray, thumbnails: thumbnails)
                    .rotationEffect(.degrees(5)).offset(x: 4, y: 1).opacity(0.9)
                TrayThumbnail(item: items[0], tray: tray, thumbnails: thumbnails)
                Text("\(items.count)")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
                    .overlay(Capsule().stroke(Color.white.opacity(0.25)))
                    .offset(x: 26, y: -30)
            }
            .frame(width: 76, height: 76)
            Text("\(items.count) captures")
                .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).frame(width: 84)
        }
        .padding(6)
        .modifier(SelectionLook(state: tray.selection.state(of: entry.ids), hovering: hovering))
        .overlay(TrayCardInteraction(
            tray: tray,
            onClick: { modifiers, _ in
                if modifiers.contains(.command) || modifiers.contains(.shift) {
                    tray.click(entry.ids, modifiers: modifiers)
                } else {
                    tray.openStack(entry)
                }
            },
            dragItems: { tray.dragItems(for: entry.ids) },
            menu: {
                let menu = NSMenu()
                menu.addItem(CaptureMenuItem(title: "Open Stack") { tray.openStack(entry) })
                addCopyAndRemove(to: menu, ids: entry.ids, tray: tray)
                return menu
            }))
        .scaleEffect(hovering ? 1.03 : 1)
        .animation((hovering ? IslandMotion.hoverIn : IslandMotion.hoverOut).animation, value: hovering)
        .onHover { hovering = $0 }
    }
}

/// An open stack's header: "N captures" with a chevron; a click closes the stack.
struct StackPill: View {
    let count: Int
    let close: () -> Void

    var body: some View {
        Button(action: close) {
            HStack(spacing: 4) {
                Text("\(count) captures").font(.system(size: 11, weight: .semibold))
                Image(systemName: "chevron.up").font(.system(size: 9, weight: .bold))
            }
            .foregroundStyle(.white.opacity(0.85))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Capsule().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .frame(maxHeight: .infinity)
    }
}

/// Shown above the cards for a few seconds after a Remove: "Removed 6 items" and Undo.
struct RemovalBar: View {
    @ObservedObject var tray: TrayFeature

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "trash").font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
            Text(tray.removals.title)
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                .lineLimit(1).fixedSize()
            Spacer(minLength: 4)
            Button("Undo") { withAnimation(IslandMotion.contentIn.animation) { tray.undoRemove() } }
                .buttonStyle(TimerPillStyle(fill: .accentColor, foreground: .white, height: 22, font: 11))
                .fixedSize()
        }
    }
}

/// Shown above the cards while anything is selected (spec "Look").
struct SelectionBar: View {
    @ObservedObject var tray: TrayFeature

    var body: some View {
        // With Markup's fourth pill the 300 pt rail card has no room for the count, so the bar drops it whole rather
        // than squeezing it to nothing (Isaac 2026-11-12); the island's wider panel keeps it.
        ViewThatFits(in: .horizontal) {
            bar(count: true)
            bar(count: false)
        }
    }

    private func bar(count: Bool) -> some View {
        HStack(spacing: 6) {
            if count {
                // In the edge rail's card a three digit count ran about 4 pt past the page beside the fixed pills, so
                // the count shrinks a little rather than overflowing (review of feat/rail-polish, 2026-11-11).
                Text("\(tray.selection.count) selected")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.75)
                    .layoutPriority(1)
            }
            Spacer(minLength: count ? 4 : 0)
            Group {
                Button("Copy") { tray.copySelection() }
                    .buttonStyle(TimerPillStyle(fill: .accentColor, foreground: .white, height: 22, font: 11))
                // One selected screenshot opens in the Annotate editor (Isaac 2026-11-12).
                if tray.markupItem != nil {
                    Button("Markup") { tray.markupSelection() }
                        .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 22, font: 11))
                }
                Button("Remove") { tray.removeSelection() }
                    .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 22, font: 11))
                Button("Done") { tray.clearSelection() }
                    .buttonStyle(TimerPillStyle(fill: .white.opacity(0.12), foreground: .white.opacity(0.85), height: 22, font: 11))
            }
            .fixedSize()
        }
    }
}
