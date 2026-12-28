import AppKit
import IslandCore
import SwiftUI

/// Shows a `MarkupHint` beside the pointer (Isaac 2026-12-28: "yes add a onscreen label"). Never recorded, by the
/// ring's two rules: it has no recording identifier, and its window is left out of every capture. It takes neither
/// the keyboard nor the mouse, so a drag through it draws as if it were not there.
final class MarkupHintWindow: NSPanel {
    /// Ends the hold, then the fade. One at a time: a new label takes over from the last.
    private var timer: Timer?
    private static let fadeKey = "fade"

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        sharingType = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        ignoresMouseEvents = true
        contentView?.wantsLayer = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// `pointer` and `bounds` are in AppKit screen points. It stays where it appears.
    func show(_ hint: MarkupHint, pointer: CGPoint, in bounds: CGRect) {
        timer?.invalidate()
        let host = NSHostingView(rootView: MarkupHintView(hint: hint))
        let frame = MarkupHint.frame(size: host.fittingSize, pointer: pointer, in: bounds)
        // The window's size is set here, never by the view's.
        host.sizingOptions = []
        host.frame = CGRect(origin: .zero, size: frame.size)
        contentView?.layer?.removeAnimation(forKey: Self.fadeKey)
        contentView?.subviews = [host]
        setFrame(frame, display: true)
        orderFrontRegardless()
        // High: over the last one when keys come quickly.
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: hint.text,
                                        .priority: NSAccessibilityPriorityLevel.high.rawValue])
        after(MarkupHint.hold) { $0.fadeOut() }
    }

    /// Gone at once: drawing ended.
    func hide() {
        timer?.invalidate()
        timer = nil
        orderOut(nil)
        contentView?.layer?.removeAnimation(forKey: Self.fadeKey)
        contentView?.subviews = []
    }

    /// The recording ended.
    func tearDown() {
        hide()
        close()
    }

    private func fadeOut() {
        let duration = MarkupHint.fade(reduceMotion: ReduceMotion.isOn)
        guard duration > 0 else { return hide() }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = duration
        // Stays faded until `hide`, which may come a frame later.
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        contentView?.layer?.add(fade, forKey: Self.fadeKey)
        after(duration) { $0.hide() }
    }

    private func after(_ delay: TimeInterval, _ action: @escaping @MainActor (MarkupHintWindow) -> Void) {
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        // Common modes: a drag keeps the run loop in event tracking.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }
}

struct MarkupHintView: View {
    let hint: MarkupHint

    /// `.circular`: the default capsule draws a stray line beside its ends at this size.
    private let pill = Capsule(style: .circular)

    var body: some View {
        HStack(spacing: 7) {
            icon
            Text(hint.text)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white)
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(pill.fill(MarkupPlate.fill))
        .overlay(pill.strokeBorder(MarkupPlate.edge, lineWidth: 1))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var icon: some View {
        switch hint.icon {
        case .symbol(let name, let color):
            Image(systemName: name)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color.map { Color(nsColor: $0.nsColor) } ?? .white)
        case .dot(let color):
            Circle().fill(Color(nsColor: color.nsColor)).frame(width: 14, height: 14)
        }
    }
}
