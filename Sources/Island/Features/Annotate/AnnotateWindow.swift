import AppKit
import SwiftUI
import IslandCore

/// The editor window (spec "The window"): toolbar, options bar, canvas, bottom bar.
final class AnnotateWindowController: NSWindowController, NSWindowDelegate {
    let model: AnnotateModel
    var onClosed: () -> Void = {}

    init(model: AnnotateModel, canvas: NSView) {
        self.model = model
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let chrome: CGFloat = 44 + 36 + 42
        let fit = min(1, screen.width * 0.8 / model.document.imageSize.width,
                      (screen.height * 0.8 - chrome) / model.document.imageSize.height)
        let size = CGSize(width: max(600, model.document.imageSize.width * fit + 80),
                          height: max(420, model.document.imageSize.height * fit + chrome + 60))
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = CGSize(width: 600, height: 420)
        window.isReleasedWhenClosed = false
        window.title = model.item.name
        super.init(window: window)
        window.delegate = self
        window.contentView = NSHostingView(rootView: AnnotateRootView(model: model, canvas: canvas))
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    /// Closing with unsaved changes asks first (spec "Saving").
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        model.commitPendingEdits()
        guard model.hasChanges else { return true }
        let alert = NSAlert()
        alert.messageText = "Save your changes?"
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Don't Save")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            model.onDone()
            return false
        case .alertSecondButtonReturn:
            return true
        default:
            return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClosed()
    }
}

/// Hosts the AppKit canvas inside the SwiftUI layout.
struct CanvasHost: NSViewRepresentable {
    let canvas: NSView
    func makeNSView(context: Context) -> NSView { canvas }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct AnnotateRootView: View {
    @ObservedObject var model: AnnotateModel
    let canvas: NSView

    var body: some View {
        VStack(spacing: 0) {
            ToolBar(model: model).frame(height: 44)
            OptionsBar(model: model).frame(height: 36)
            CanvasHost(canvas: canvas)
            BottomBar(model: model).frame(height: 42)
        }
        .ignoresSafeArea()
    }
}

private struct ToolButton: View {
    let symbol: String
    let help: String
    let on: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(on ? Color.white : Color.primary.opacity(0.8))
                .frame(width: 30, height: 26)
                .background(RoundedRectangle(cornerRadius: 6).fill(on ? Color.accentColor : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

private struct ToolBar: View {
    @ObservedObject var model: AnnotateModel

    var body: some View {
        HStack(spacing: 2) {
            // Room for the window's own close, minimise and zoom buttons.
            Spacer().frame(width: 72)
            ForEach(MarkTool.toolbar, id: \.self) { tool in
                ToolButton(symbol: tool.symbol, help: "\(tool.title) (\(String(tool.key ?? " ").uppercased()))",
                           on: model.tool == tool) {
                    tool == .crop && model.cropping ? model.applyCrop() : model.choose(tool)
                }
            }
            Spacer()
            ToolButton(symbol: "arrow.uturn.backward", help: "Undo (⌘Z)", on: false, action: model.undo)
                .disabled(!model.history.canUndo).opacity(model.history.canUndo ? 1 : 0.35)
            ToolButton(symbol: "arrow.uturn.forward", help: "Redo (⇧⌘Z)", on: false, action: model.redo)
                .disabled(!model.history.canRedo).opacity(model.history.canRedo ? 1 : 0.35)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct OptionsBar: View {
    @ObservedObject var model: AnnotateModel

    var body: some View {
        let tool = model.optionsTool
        let style = model.style(for: tool)
        HStack(spacing: 10) {
            Text(tool.title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            if tool == .arrow {
                HStack(spacing: 4) {
                    ForEach(ArrowStyle.allCases, id: \.self) { arrow in
                        ToolButton(symbol: arrow.symbol, help: arrow.rawValue.capitalized, on: style.arrow == arrow) {
                            model.setArrowStyle(arrow)
                        }
                    }
                }
                Divider().frame(height: 18)
            }
            if tool == .text {
                Picker("Style", selection: Binding(get: { style.text }, set: { model.setTextStyle($0) })) {
                    ForEach(TextStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .labelsHidden()
                .frame(width: 110)
                Divider().frame(height: 18)
            }
            if tool.usesColor {
                HStack(spacing: 7) {
                    ForEach(Array(MarkColor.palette.enumerated()), id: \.offset) { _, color in
                        Button { model.setColor(color) } label: {
                            Circle().fill(Color(nsColor: color.nsColor)).frame(width: 16, height: 16)
                                .overlay(Circle().stroke(Color.black.opacity(0.15), lineWidth: 1))
                                .overlay(Circle().stroke(Color.primary, lineWidth: 2).padding(-3)
                                    .opacity(style.color == color ? 1 : 0))
                        }
                        .buttonStyle(.plain)
                    }
                    ColorPicker("", selection: Binding(
                        get: { Color(nsColor: style.color.nsColor) },
                        set: { color in
                            let ns = NSColor(color).usingColorSpace(.sRGB) ?? .red
                            model.setColor(MarkColor(Double(ns.redComponent), Double(ns.greenComponent),
                                                     Double(ns.blueComponent), Double(ns.alphaComponent)))
                        }), supportsOpacity: false)
                        .labelsHidden()
                }
                Divider().frame(height: 18)
            }
            if tool.usesWidth {
                HStack(spacing: 6) {
                    ForEach(MarkWidth.allCases, id: \.self) { width in
                        Button { model.setWidth(width) } label: {
                            RoundedRectangle(cornerRadius: width.stroke / 2)
                                .fill(Color.primary.opacity(style.width == width ? 0.9 : 0.4))
                                .frame(width: 18, height: width.stroke)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.plain)
                        .help(["Thin", "Medium", "Thick"][width.rawValue])
                    }
                }
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.5))
    }
}

private struct BottomBar: View {
    @ObservedObject var model: AnnotateModel

    var body: some View {
        let size = model.cropDraft?.size ?? model.document.renderedSize
        HStack {
            Text("\(Int(size.width.rounded())) × \(Int(size.height.rounded()))")
                .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
            Spacer()
            Button("Copy", action: model.onCopy)
            // No default-button shortcut: Return is the canvas's (MarkKeys), so it never fires while typing or cropping.
            Button(model.isSaving ? "Saving" : "Done", action: model.onDone)
                .disabled(model.isSaving)
        }
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}
