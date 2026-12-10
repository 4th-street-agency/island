import AppKit
import Combine
import SwiftUI
import IslandCore

/// What every break screen shows: the break in progress (kept through the fade out, so the text holds still while
/// it fades) and which screen has the pointer, the only one with the buttons.
@MainActor
final class BreakScreenModel: ObservableObject {
    struct Session: Equatable {
        let kind: BreakKind
        let startedAt: Date
        let endsAt: Date
    }

    @Published var session: Session?
    @Published var controlsScreen = 0
    /// The landscape or photo this break shows, or nil for the dimmed desktop. Chosen once per break, shared by every
    /// display.
    @Published var art: String?
}

/// The full-screen break (spec 5.1): one window per display, above everything, over a dark blur of the desktop.
/// It follows `BreaksFeature.onBreak` and never owns the timing: the break starts and ends in the scheduler, and
/// this fades the windows in and out to match.
@MainActor
final class BreakWindowController {
    static let fade: TimeInterval = 0.6
    /// Two Escapes this close together skip, when skipping is allowed.
    static let doubleEscapeWindow: TimeInterval = 1

    private let breaks: BreaksFeature
    private let model = BreakScreenModel()
    private var windows: [BreakPanel] = []
    /// From a break's start until its fade out finishes. Kept apart from `windows`, which can be briefly empty
    /// while the displays change.
    private var isShowing = false
    private var isFadingOut = false
    /// Bumped each time a break shows, so a fade out that a new break interrupted does not tear it down.
    private var generation = 0
    private var previousApp: NSRunningApplication?
    private var lastEscape: Date?
    private var monitors: [Any] = []
    /// While a break shows: another app becoming active (Cmd-Tab, a call app) hands the keyboard back to the break.
    private var activationObserver: NSObjectProtocol?
    private var lastKeyboardTakeBack = Date.distantPast
    private var subscription: AnyCancellable?
    private var screenObserver: NSObjectProtocol?

    init(breaks: BreaksFeature) {
        self.breaks = breaks
        // `@Published` sends before the property changes, so use the value it sends.
        subscription = breaks.$onBreak.sink { [weak self] current in
            MainActor.assumeIsolated { self?.update(current) }
        }
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.screensChanged() } }
    }

    private func update(_ current: (kind: BreakKind, endsAt: Date)?) {
        guard let current else {
            if isShowing && !isFadingOut { hide() }
            return
        }
        let session = BreakScreenModel.Session(kind: current.kind, startedAt: breaks.scheduler.breakStartedAt ?? Date(),
                                               endsAt: current.endsAt)
        if model.session != session { model.session = session }
        if !isShowing || isFadingOut { show() }
    }

    // MARK: Showing and hiding

    private func show() {
        generation += 1
        isFadingOut = false
        // Each showing is a new break (a break that interrupts a fade out included), so it takes the next image.
        // Your photos takes the photo prepared before the break, if one is ready and still in memory; otherwise
        // (no access, an empty source, a download not done) that break shows a landscape. It never waits on Photos.
        let background = BreakBackground(rawValue: Prefs.string(.breaksBackground)) ?? .prefDefault
        let photo = background == .photos
            ? PhotoArtProvider.shared.take().flatMap { BreakArtLibrary.image($0) != nil ? $0 : nil }
            : nil
        let slug = BreakArtChoice.key(background: background, photo: photo, landscape: { BreakArtPicker.shared.next() })
        model.art = slug.flatMap { BreakArtLibrary.image($0) != nil ? $0 : nil }
        // The app to hand the keyboard back to afterwards: a regular app, not Island or the login window.
        if previousApp == nil, let frontmost = NSWorkspace.shared.frontmostApplication, frontmost != .current,
           frontmost.activationPolicy == .regular {
            previousApp = frontmost
        }
        if !isShowing {
            isShowing = true
            lastEscape = nil
            buildWindows(alpha: 0)
            installMonitors()
            watchActivation()
        }
        for window in windows { window.ignoresMouseEvents = false }
        NSApp.activate()
        windows.first?.makeKey()
        fade(to: 1, timing: .easeOut)
    }

    private func hide() {
        isFadingOut = true
        let started = generation
        // Clicks go through at once, rather than being eaten for the length of the fade.
        for window in windows { window.ignoresMouseEvents = true }
        // Hand the keyboard back at once, but only if Island still has it (an app that became active in the moment
        // the break ended keeps it).
        if NSApp.isActive, windows.contains(where: \.isKeyWindow) {
            if let previousApp, !previousApp.isTerminated {
                previousApp.activate()
            } else if !hasOtherKeyableWindow {
                // Island itself was frontmost with nothing to give the keyboard to: leave it inactive rather
                // than active with no key window. (A visible Settings window keeps the keyboard.)
                NSApp.deactivate()
            }
        }
        previousApp = nil
        // With no windows there is nothing to animate, and the completion may never run (displays asleep).
        if windows.isEmpty { finishFadeOut(started); return }
        fade(to: 0, timing: .easeIn) { [weak self] in self?.finishFadeOut(started) }
        // Safety net: if the completion never runs, the break screen must still reset, or the next break would
        // find it "showing" and build nothing. Guarded like the completion, so a second run does nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fade + 2) { [weak self] in
            MainActor.assumeIsolated { self?.finishFadeOut(started) }
        }
    }

    /// Tears the windows down once the fade out that began at `started` is over, unless a new break has shown
    /// since (`generation`) or it was already torn down.
    private func finishFadeOut(_ started: Int) {
        guard generation == started, isFadingOut else { return }
        tearDown()
    }

    /// Another Island window that can take the keyboard (Settings), apart from the break screen and the island.
    private var hasOtherKeyableWindow: Bool {
        NSApp.windows.contains { $0.isVisible && $0.canBecomeKey && !($0 is BreakPanel) && !($0 is IslandPanel) }
    }

    private func fade(to alpha: CGFloat, timing: CAMediaTimingFunctionName,
                      then done: (@MainActor @Sendable () -> Void)? = nil) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Self.fade
            context.timingFunction = CAMediaTimingFunction(name: timing)
            for window in windows { window.animator().alphaValue = alpha }
        }, completionHandler: { MainActor.assumeIsolated { done?() } })
    }

    private func tearDown() {
        for window in windows { window.orderOut(nil) }
        windows = []
        removeMonitors()
        if let activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(activationObserver) }
        activationObserver = nil
        isShowing = false
        isFadingOut = false
        model.session = nil
        lastEscape = nil
    }

    /// A display added, removed or rearranged mid-break: new windows for the new layout, fully shown. A moment with
    /// no screens at all (sleep, wake, a display dropping out) keeps the old windows until the screens come back.
    private func screensChanged() {
        guard isShowing, !isFadingOut, !NSScreen.screens.isEmpty else { return }
        for window in windows { window.orderOut(nil) }
        buildWindows(alpha: 1)
        windows.first?.makeKey()
    }

    private func buildWindows(alpha: CGFloat) {
        let screens = NSScreen.screens
        windows = screens.enumerated().map { index, screen in
            let window = BreakPanel(frame: screen.frame)
            window.contentView = Self.content(BreakScreenView(model: model, breaks: breaks, screenIndex: index),
                                              size: screen.frame.size)
            window.alphaValue = alpha
            window.orderFrontRegardless()
            return window
        }
        updateControlsScreen()
    }

    /// The blur, a 68% black wash over it (dark over light windows too, and with Reduce transparency), and the
    /// SwiftUI view on top.
    private static func content(_ view: BreakScreenView, size: CGSize) -> NSView {
        let bounds = NSRect(origin: .zero, size: size)
        let blur = NSVisualEffectView(frame: bounds)
        blur.material = .fullScreenUI
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.autoresizingMask = [.width, .height]
        let wash = NSView(frame: bounds)
        wash.wantsLayer = true
        wash.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.68).cgColor
        wash.autoresizingMask = [.width, .height]
        blur.addSubview(wash)
        let host = FirstMouseHostingView(rootView: view)
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        blur.addSubview(host)
        return blur
    }

    // MARK: Pointer and keyboard

    private func installMonitors() {
        // Never two of each: a second keyDown monitor would count one Escape press twice and skip.
        removeMonitors()
        let moved: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged]
        if let local = NSEvent.addLocalMonitorForEvents(matching: moved, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.updateControlsScreen() }
            return event
        }) { monitors.append(local) }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: moved, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.updateControlsScreen() }
        }) { monitors.append(global) }
        // Every key press on a break window stops here: Escape counts toward a skip, and nothing else beeps.
        if let keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            let isEscape = event.keyCode == 53
            let consumed = MainActor.assumeIsolated { () -> Bool in
                guard let self, let window = event.window, self.windows.contains(where: { $0 === window }) else { return false }
                if isEscape && !event.isARepeat { self.escapePressed() }
                return true
            }
            return consumed ? nil : event
        }) { monitors.append(keys) }
    }

    /// Typing and double Escape only reach the break while it has the keyboard, so another app becoming active
    /// mid-break (Cmd-Tab) gives it straight back (stress test 2026-10-30). At most twice a second, so an app that keeps
    /// activating itself cannot start a tug of war.
    private func watchActivation() {
        guard activationObserver == nil else { return }
        let own = ProcessInfo.processInfo.processIdentifier
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let other = app.map { $0.processIdentifier != own } ?? false
            MainActor.assumeIsolated { if other { self?.takeKeyboardBack() } }
        }
    }

    private func takeKeyboardBack() {
        let now = Date()
        guard isShowing, !isFadingOut, now.timeIntervalSince(lastKeyboardTakeBack) >= 0.5 else { return }
        lastKeyboardTakeBack = now
        NSApp.activate()
        let index = model.controlsScreen
        (windows.indices.contains(index) ? windows[index] : windows.first)?.makeKey()
    }

    private func removeMonitors() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
    }

    private func updateControlsScreen() {
        let pointer = NSEvent.mouseLocation
        guard let index = NSScreen.screens.firstIndex(where: { NSMouseInRect(pointer, $0.frame, false) }),
              index != model.controlsScreen else { return }
        model.controlsScreen = index
    }

    private func escapePressed() {
        guard Prefs.bool(.breaksDoubleEscapeSkips) else { return }
        let now = Date()
        if let last = lastEscape, now.timeIntervalSince(last) <= Self.doubleEscapeWindow, breaks.canSkip {
            lastEscape = nil
            breaks.skip()
        } else {
            lastEscape = now
        }
    }
}

/// Borderless and above everything, on every Space and over full screen apps. It takes clicks (so nothing behind
/// it gets them) and the keyboard. Non-activating, so it can be key even if Island is not allowed to activate.
final class BreakPanel: NSPanel {
    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        appearance = NSAppearance(named: .darkAqua)
        animationBehavior = .none
        isMovable = false
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        acceptsMouseMovedEvents = true
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: The view

/// One display's break screen. Every display shows the countdown; only the one with the pointer has the buttons
/// (the others keep them laid out but invisible, so nothing moves when the pointer crosses over).
struct BreakScreenView: View {
    @ObservedObject var model: BreakScreenModel
    @ObservedObject var breaks: BreaksFeature
    let screenIndex: Int

    var body: some View {
        // Over the blur and the wash (the landscape is opaque); without one, the dimmed desktop shows as before.
        BreakArtStage(slug: model.art, startedAt: model.session?.startedAt ?? .distantPast,
                      duration: model.session.map { $0.endsAt.timeIntervalSince($0.startedAt) } ?? 0) {
            Group {
                if let session = model.session {
                    // Ticks on the break's own seconds, so the readout changes exactly as each second is used up.
                    TimelineView(.periodic(from: session.startedAt, by: 1)) { context in
                        BreakContent(session: session, now: context.date, breaks: breaks,
                                     showsControls: model.controlsScreen == screenIndex)
                    }
                    // A new break gets fresh view state (the Balanced ring), even in reused windows.
                    .id(session.startedAt)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // Every display, not only the one with the buttons: what time it is, without leaving the break.
            .overlay(alignment: .top) {
                if model.session != nil { BreakClock().padding(.top, BreakClock.topInset) }
            }
        }
    }
}

/// The time and date at the top center of a break screen (round 8). 40 pt down, which also clears a MacBook's
/// notch (about 33 pt). It redraws exactly on each minute, and only then.
struct BreakClock: View {
    static let topInset: CGFloat = 40
    @Environment(\.breakGlass) private var glass

    var body: some View {
        let ink = BreakInk.color(glass)
        TimelineView(.everyMinute) { context in
            VStack(spacing: 4) {
                Text(BreakText.clock(context.date))
                    .font(.system(size: 22, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ink.opacity(glass == nil ? 0.7 : 0.9))
                Text(BreakText.clockDate(context.date))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink.opacity(glass == nil ? 0.5 : 0.7))
            }
            .accessibilityElement(children: .combine)
            // On the landscapes, a small pill of the same glass as the card.
            .padding(.horizontal, glass == nil ? 0 : 20)
            .padding(.vertical, glass == nil ? 0 : 10)
            .breakGlass(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .allowsHitTesting(false)
    }
}

/// The middle of a break screen. Also drawn, scaled down and without input, as the Breaks page preview in Settings.
struct BreakContent: View {
    let session: BreakScreenModel.Session
    let now: Date
    @ObservedObject var breaks: BreaksFeature
    let showsControls: Bool
    /// The Settings preview: no break is running, so Skip is drawn as it is once it can be used.
    var preview = false
    @Environment(\.breakGlass) private var glass

    var body: some View {
        let ink = BreakInk.color(glass)
        VStack(spacing: 0) {
            // On the landscapes, everything but the buttons sits on one card of light frosted glass.
            VStack(spacing: 0) {
                Image(systemName: IslandSymbols.screenBreak)
                    .font(.system(size: 40, weight: .medium))
                    .foregroundStyle(ink.opacity(0.9))
                Text(message)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.9))
                    .multilineTextAlignment(.center)
                    .padding(.top, 18)
                Text(readout)
                    .font(.system(size: 96, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ink)
                    .padding(.top, 6)
                ProgressBar(fraction: BreakBar.glideTarget(startedAt: session.startedAt, endsAt: session.endsAt, at: now))
                    .frame(width: 260, height: 4)
            }
            .padding(.horizontal, glass == nil ? 0 : 56)
            .padding(.vertical, glass == nil ? 0 : 36)
            .breakGlass(RoundedRectangle(cornerRadius: 28, style: .continuous))
            controls
                .padding(.top, 40)
                .opacity(showsControls ? 1 : 0)
                .allowsHitTesting(showsControls)
        }
        .padding(.horizontal, 16)
    }

    private var message: String {
        if session.kind == .long { return "Long break. Stand up and stretch." }
        let text = Prefs.string(.breaksMessage).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? "Look at something far away" : text
    }

    /// mm:ss of what is left. The small allowance keeps a tick that lands a hair early from reading a second high.
    private var readout: String {
        let left = max(0, Int((session.endsAt.timeIntervalSince(now) - 0.05).rounded(.up)))
        return String(format: "%02d:%02d", left / 60, left % 60)
    }

    private var controls: some View {
        let canPostpone = breaks.scheduler.canPostpone
        return VStack(spacing: 12) {
            HStack(spacing: 10) {
                // A call ringing: ends the break without a skip, in every enforcement (stress test 2026-10-30).
                if let call = breaks.incomingCall, !preview {
                    Button("Answer call") { breaks.answerCall() }
                        .buttonStyle(BreakPillStyle())
                        .help("End the break and go to \(call)")
                }
                switch breaks.scheduler.settings.enforcement {
                case .casual:
                    Button("Skip") { breaks.skip() }.buttonStyle(BreakPillStyle())
                case .balanced:
                    BalancedSkip(startedAt: session.startedAt, ready: preview || breaks.scheduler.canSkip(now: now)) { breaks.skip() }
                case .hardcore:
                    EmptyView()
                }
                Button("+1m") { breaks.postpone(60) }.buttonStyle(BreakPillStyle()).disabled(!canPostpone)
                Button("+5m") { breaks.postpone(300) }.buttonStyle(BreakPillStyle()).disabled(!canPostpone)
            }
            Text("No snoozes left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(BreakInk.color(glass).opacity(glass == nil ? 0.55 : 0.75))
                .padding(.horizontal, glass == nil ? 0 : 12)
                .padding(.vertical, glass == nil ? 0 : 5)
                .breakGlass(Capsule())
                .opacity(canPostpone ? 0 : 1)
        }
    }
}

/// Balanced Skip: disabled for the first seconds of the break while a ring fills around it, then usable.
private struct BalancedSkip: View {
    let startedAt: Date
    let ready: Bool
    let action: () -> Void
    @State private var fill: CGFloat = 0
    @Environment(\.breakGlass) private var glass

    var body: some View {
        Button("Skip", action: action)
            .buttonStyle(BreakPillStyle())
            .disabled(!ready)
            .overlay {
                Capsule()
                    .trim(from: 0, to: fill)
                    .stroke(BreakInk.color(glass).opacity(0.85), style: StrokeStyle(lineWidth: 2, lineCap: .round))
                    .opacity(ready ? 0 : 1)
                    .animation(.easeOut(duration: 0.25), value: ready)
                    .allowsHitTesting(false)
            }
            .onAppear {
                let delay = BreakScheduler.balancedSkipDelay
                let elapsed = min(delay, max(0, Date().timeIntervalSince(startedAt)))
                fill = elapsed / delay
                withAnimation(.linear(duration: delay - elapsed)) { fill = 1 }
            }
    }
}

private struct ProgressBar: View {
    let fraction: Double
    @Environment(\.breakGlass) private var glass

    var body: some View {
        let ink = BreakInk.color(glass)
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(ink.opacity(0.16))
                Capsule().fill(ink.opacity(0.8))
                    .frame(width: proxy.size.width * fraction)
                    // Each second's tick glides, linearly over that second, to where the next tick will be: a steady
                    // fill with no per-frame redraw (Core Animation draws the frames in between).
                    .animation(.linear(duration: BreakBar.glideDuration), value: fraction)
            }
        }
    }
}

/// A white-on-dark capsule (ink on glass over the landscapes) that shrinks a little while pressed and dims when
/// disabled.
private struct BreakPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PillLabel(configuration: configuration)
    }

    private struct PillLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.breakGlass) private var glass

        var body: some View {
            configuration.label
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(BreakInk.color(glass))
                .lineLimit(1)
                .padding(.horizontal, 20)
                .frame(height: 36)
                .breakGlass(Capsule())
                .background(Capsule().fill((glass == nil ? Color.white : BreakInk.color(glass))
                    .opacity(configuration.isPressed ? (glass == nil ? 0.26 : 0.12) : (glass == nil ? 0.16 : 0))))
                .contentShape(Capsule())
                .opacity(isEnabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .animation(IslandMotion.pressRelease.animation, value: configuration.isPressed)
        }
    }
}
