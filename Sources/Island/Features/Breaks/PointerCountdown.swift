import AppKit
import SwiftUI
import IslandCore

/// The seconds to a break beside the pointer during the pre-break countdown (Isaac 2026-10-30: "sometimes I miss the
/// countdown notif in the menu bar"). A small click-through pill, the break symbol and "9", 16 pt right of and below
/// the pointer (`PointerCountdownLayout`), on every Space and on the display with the pointer. `BreaksFeature` shows
/// it each second of the countdown and hides it when the break starts or the countdown is cancelled. It fades in and
/// out, except with Reduce Motion.
@MainActor
final class PointerCountdown {
    static let fade: TimeInterval = 0.15

    private let model = PointerCountdownModel()
    private var panel: PointerCountdownPanel?
    private var host: NSView?
    private var monitors: [Any] = []
    private var isShowing = false

    /// Shows the label (or updates its number) beside the pointer.
    func show(seconds: String) {
        if model.seconds != seconds { model.seconds = seconds }
        if !isShowing {
            isShowing = true
            let panel = self.panel ?? makePanel()
            installMonitors()
            follow()
            panel.alphaValue = Self.reduceMotion ? 1 : 0
            panel.orderFrontRegardless()
            if !Self.reduceMotion {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = Self.fade
                    panel.animator().alphaValue = 1
                }
            }
        } else {
            follow()
        }
    }

    func hide() {
        guard isShowing else { return }
        isShowing = false
        removeMonitors()
        guard let panel else { return }
        if Self.reduceMotion {
            panel.orderOut(nil)
            return
        }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fade
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // A countdown that started again during the fade keeps the label.
                guard let self, !self.isShowing else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func makePanel() -> PointerCountdownPanel {
        let host = NSHostingView(rootView: PointerCountdownLabel(model: model))
        let panel = PointerCountdownPanel(contentRect: NSRect(origin: .zero, size: host.fittingSize))
        panel.contentView = host
        self.panel = panel
        self.host = host
        return panel
    }

    /// Moves the label to the pointer, on the screen the pointer is on.
    private func follow() {
        guard let panel, let host else { return }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main
        else { return }
        let frame = PointerCountdownLayout.frame(pointer: pointer, size: host.fittingSize, screen: screen.frame)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }

    private func installMonitors() {
        removeMonitors()
        let moves: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: moves, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.follow() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: moves, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.follow() }
            return event
        }) { monitors.append(local) }
    }

    private func removeMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }
}

/// Borderless, see-through to clicks, above other windows and over full screen apps, on every Space. It never takes
/// the keyboard or the focus.
private final class PointerCountdownPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class PointerCountdownModel: ObservableObject {
    @Published var seconds = ""
}

/// The break symbol and the seconds left, white on a dark pill.
private struct PointerCountdownLabel: View {
    @ObservedObject var model: PointerCountdownModel

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: IslandSymbols.screenBreak)
                .font(.system(size: 11, weight: .semibold))
            Text(model.seconds)
                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                // Room for two digits, so the pill keeps its width as the seconds count down.
                .frame(minWidth: 15)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(Capsule().fill(Color.black.opacity(0.82)))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Break in \(model.seconds)")
    }
}
