import AppKit
import SwiftUI
import IslandCore

struct ClipboardPage: View {
    @ObservedObject var clipboard: ClipboardFeature
    @State private var query = ""
    @State private var kind = ClipKindFilter.all
    /// The row Up, Down and Return act on; nil until an arrow key picks one (Return then copies the top row).
    @State private var chosen: UUID?

    var body: some View {
        if !clipboard.isEnabled {
            EmptyPanelState(symbol: "doc.on.clipboard", title: "Clipboard history is off",
                            detail: "Turn it on to keep what you copy, encrypted on this Mac.",
                            action: ("Turn on", { Prefs.set(true, .clipboardEnabled) }))
        } else if clipboard.entries.isEmpty {
            EmptyPanelState(symbol: "doc.on.clipboard", title: "Nothing copied yet",
                            detail: "Text, links, images and files you copy show up here. Password managers are always skipped.")
        } else {
            let shown = ClipboardSearch.filter(clipboard.entries, query: query, kind: kind, appName: clipboard.appName(for:))
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ClipSearchField(text: $query,
                                    onMove: { offset in chosen = ClipboardSearch.move(from: chosen, by: offset, in: shown.map(\.id)) },
                                    onSubmit: { copyChosen(in: shown) })
                    Button("Clear") { withAnimation(IslandMotion.contentOut.animation) { clipboard.clearHistory() } }
                        .buttonStyle(IslandButtonStyle())
                }
                HStack(spacing: 4) {
                    ForEach(ClipKindFilter.allCases) { filter in
                        ClipKindChip(title: filter.title, isOn: kind == filter) { kind = filter }
                    }
                    Spacer(minLength: 6)
                    // In the rail's 300 wide card the count gives way first, so no chip breaks onto two lines: it drops
                    // its word ("394", "12/394") rather than truncating (final review 2026-11-10).
                    let all = shown.count == clipboard.entries.count
                    ViewThatFits(in: .horizontal) {
                        countText(all ? "\(shown.count) items" : "\(shown.count) of \(clipboard.entries.count)")
                        countText(all ? "\(shown.count)" : "\(shown.count)/\(clipboard.entries.count)")
                    }
                    .layoutPriority(-1)
                }
                if shown.isEmpty {
                    Text("No matches")
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.45))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: false) {
                            LazyVStack(spacing: 3) {
                                ForEach(shown) { entry in
                                    ClipRow(entry: entry, clipboard: clipboard, isChosen: entry.id == chosen).id(entry.id)
                                }
                            }
                        }
                        .onChange(of: chosen) { _, id in
                            guard let id else { return }
                            withAnimation(IslandMotion.hoverIn.animation) { proxy.scrollTo(id) }
                        }
                    }
                }
            }
            .onChange(of: query) { chosen = nil }
            .onChange(of: kind) { chosen = nil }
        }
    }

    private func countText(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.45))
            .lineLimit(1).fixedSize()
    }

    /// Return: copies the chosen row, or the top one when none is chosen.
    private func copyChosen(in shown: [ClipEntry]) {
        guard let entry = shown.first(where: { $0.id == chosen }) ?? shown.first else { return }
        clipboard.copyBack(entry)
    }
}

/// One kind chip: All, Text, Links, Images, Files.
struct ClipKindChip: View {
    let title: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10, weight: .semibold))
                .lineLimit(1).fixedSize()
                .foregroundStyle(isOn ? Color.black : .white.opacity(0.7))
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Capsule().fill(isOn ? Color.white.opacity(0.9) : .white.opacity(0.08)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle())
    }
}

/// The search field: an AppKit text field, so Up, Down and Return reach the list while it has the keyboard.
/// It takes the keyboard when the tab appears in a panel that already has it.
struct ClipSearchField: NSViewRepresentable {
    @Binding var text: String
    let onMove: (Int) -> Void
    let onSubmit: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSView {
        let field = NSTextField()
        field.isBordered = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byTruncatingTail
        field.cell?.isScrollable = true
        field.font = .systemFont(ofSize: 12)
        field.textColor = .white
        field.placeholderAttributedString = NSAttributedString(
            string: "Search", attributes: [.foregroundColor: NSColor.white.withAlphaComponent(0.4), .font: NSFont.systemFont(ofSize: 12)])
        field.delegate = context.coordinator
        field.stringValue = text
        context.coordinator.field = field

        let icon = NSImageView(image: NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil) ?? NSImage())
        icon.contentTintColor = NSColor.white.withAlphaComponent(0.45)
        icon.symbolConfiguration = .init(pointSize: 11, weight: .semibold)

        let box = NSStackView(views: [icon, field])
        box.orientation = .horizontal
        box.spacing = 5
        box.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
        box.wantsLayer = true
        box.layer?.cornerRadius = 8
        box.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        DispatchQueue.main.async {
            guard let window = field.window, window.isKeyWindow else { return }
            window.makeFirstResponder(field)
        }
        return box
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.parent = self
        if let field = context.coordinator.field, field.stringValue != text { field.stringValue = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSView, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 200, height: 24)
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var parent: ClipSearchField
        weak var field: NSTextField?

        init(_ parent: ClipSearchField) { self.parent = parent }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField else { return }
            parent.text = field.stringValue
        }

        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            switch selector {
            case #selector(NSResponder.moveUp(_:)): parent.onMove(-1)
            case #selector(NSResponder.moveDown(_:)): parent.onMove(1)
            case #selector(NSResponder.insertNewline(_:)): parent.onSubmit()
            default: return false
            }
            return true
        }
    }
}

struct ClipRow: View {
    let entry: ClipEntry
    @ObservedObject var clipboard: ClipboardFeature
    var isChosen = false
    @State private var hovering = false
    @State private var copied = false
    @Environment(\.narrowPage) private var narrow

    var body: some View {
        HStack(spacing: 8) {
            leading.frame(width: 22, height: 22)
            if narrow {
                // The edge rail's card left about eleven characters of the preview beside the pin, the app and the
                // time, so they move under it there (stress test 2026-11-11).
                VStack(alignment: .leading, spacing: 2) {
                    previewText
                    HStack(spacing: 5) { details }
                }
                Spacer(minLength: 6)
            } else {
                previewText
                Spacer(minLength: 6)
                details
            }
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
            .help(clipboard.isGone(entry) ? "The file is gone" : "Copy")
        }
        // Its files were moved or deleted: still listed (pin, delete), but greyed out.
        .opacity(clipboard.isGone(entry) ? 0.45 : 1)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(isChosen ? Color.accentColor.opacity(0.35) : .white.opacity(hovering ? 0.1 : 0.04)))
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

    private var previewText: some View {
        Text(entry.preview.isEmpty ? " " : entry.preview)
            .font(.system(size: 12)).foregroundStyle(.white).lineLimit(1)
    }

    /// The pin, the source app's icon and the time copied. In the narrow row the time keeps its own width.
    @ViewBuilder private var details: some View {
        if entry.pinned {
            Image(systemName: "pin.fill").font(.system(size: 9)).foregroundStyle(.white.opacity(0.6))
        }
        if let icon = clipboard.appIcon(for: entry.sourceApp) {
            Image(nsImage: icon).resizable().frame(width: narrow ? 12 : 14, height: narrow ? 12 : 14)
        }
        Text(entry.copiedAt, style: .relative)
            .font(.system(size: 10).monospacedDigit()).foregroundStyle(.white.opacity(0.4))
            .lineLimit(1)
            .frame(width: narrow ? nil : 84, alignment: .trailing)
    }

    /// Puts the entry back on the pasteboard and shows a checkmark on the row's copy button for a moment.
    private func copy() {
        guard clipboard.copyBack(entry) else { return }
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
