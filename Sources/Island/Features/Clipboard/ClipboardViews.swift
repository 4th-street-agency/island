import SwiftUI
import IslandCore

struct ClipboardPage: View {
    @ObservedObject var clipboard: ClipboardFeature

    var body: some View {
        if !clipboard.isEnabled {
            EmptyPanelState(symbol: "doc.on.clipboard", title: "Clipboard history is off",
                            detail: "Turn it on to keep what you copy, encrypted on this Mac.",
                            action: ("Turn on", { Prefs.set(true, .clipboardEnabled) }))
        } else if clipboard.entries.isEmpty {
            EmptyPanelState(symbol: "doc.on.clipboard", title: "Nothing copied yet",
                            detail: "Text, links, images and files you copy show up here. Password managers are always skipped.")
        } else {
            VStack(spacing: 6) {
                HStack {
                    Text("\(clipboard.entries.count) items")
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                    Spacer()
                    Button("Clear") { withAnimation(IslandMotion.contentOut.animation) { clipboard.clearHistory() } }
                        .buttonStyle(IslandButtonStyle())
                }
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 3) {
                        ForEach(clipboard.entries) { entry in
                            ClipRow(entry: entry, clipboard: clipboard)
                        }
                    }
                }
            }
        }
    }
}

struct ClipRow: View {
    let entry: ClipEntry
    @ObservedObject var clipboard: ClipboardFeature
    @State private var hovering = false
    @State private var copied = false

    var body: some View {
        HStack(spacing: 8) {
            leading.frame(width: 22, height: 22)
            Text(entry.preview.isEmpty ? " " : entry.preview)
                .font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
            Spacer(minLength: 6)
            if entry.pinned {
                Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
            }
            if let icon = clipboard.appIcon(for: entry.sourceApp) {
                Image(nsImage: icon).resizable().frame(width: 14, height: 14)
            }
            Text(entry.copiedAt, style: .relative)
                .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
                .lineLimit(1)
                .frame(width: 84, alignment: .trailing)
            Button(action: copy) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(copied ? Color.green : .white.opacity(hovering ? 0.9 : 0.55))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0.06)))
                    .contentShape(Circle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(PressScaleStyle())
            .help("Copy")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(.white.opacity(hovering ? 0.1 : 0.04)))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(perform: copy)
        .onDrag { clipboard.dragProvider(for: entry) }
        .contextMenu {
            Button("Copy", action: copy)
            Button(entry.pinned ? "Unpin" : "Pin") { clipboard.togglePin(entry) }
            Divider()
            Button("Delete", role: .destructive) { clipboard.delete(entry) }
        }
    }

    /// Puts the entry back on the pasteboard and shows a checkmark on the row's copy button for a moment.
    private func copy() {
        clipboard.copyBack(entry)
        withAnimation(IslandMotion.hoverIn.animation) { copied = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            withAnimation(IslandMotion.hoverOut.animation) { copied = false }
        }
    }

    @ViewBuilder
    private var leading: some View {
        switch entry.kind {
        case .image:
            if let image = clipboard.image(for: entry) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            } else {
                glyph("photo")
            }
        case .link: glyph("link")
        case .files: glyph("doc.fill")
        case .text: glyph("text.alignleft")
        }
    }

    private func glyph(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
    }
}
