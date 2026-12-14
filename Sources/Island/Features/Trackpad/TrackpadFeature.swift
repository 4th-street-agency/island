import AppKit
import CoreAudio
import CoreGraphics
import Foundation
import IslandCore
import os

/// Trackpad edge controls: one finger along the right edge sets the output volume, along the left edge the
/// brightness, and optional corner taps toggle Play/Pause and Mute. The level follows where the finger is on the edge
/// (`TrackpadLevel.mapped(y:)`), easing in from the system level over `TrackpadSlideLevel.easeDuration` when a slide
/// engages, and `OSDPresenter` shows it (macOS's own overlay, else the island's HUD) at most 30 times a second.
///
/// Force gate: every gesture waits for a deep press. Frames go from `MultitouchBridge` straight into `TrackpadInput`
/// on the MultitouchSupport thread; `TrackpadClickTap` asks the same input, on its own thread, whether each click
/// passes, is swallowed or is held; main drains the input's actions in order and applies them in `apply(_:)`.
/// `.arm` plays a haptic, records where the pointer is and detaches it; `.disarm` warps it back if it moved and
/// reattaches it. Ungated, a slide that has something to change detaches the pointer while it runs. A layout tap
/// (two, three or four fingers pressed deep twice) hands `.layout` to `WindowLayoutMover`.
///
/// Every exit path (lift, cancel, second contact, watchdog, settings change, feature off, sleep, device rescan,
/// `stop()`, app quit) disarms or runs `endSlide()`, which always reattaches; the tick reattaches too whenever the
/// input no longer holds the pointer. Without Accessibility the click tap does not run: gestures and the pointer
/// detach still work behind the gate, clicks are simply not held.
@MainActor
final class TrackpadFeature: IslandFeature {
    private enum SlideTarget {
        case volume(AudioObjectID)
        case brightness(CGDirectDisplayID)
    }

    private let hud: HUDFeature
    /// Set by `AppModel` to `MediaFeature.send`; false when Now Playing's bridge could not take the command.
    var sendMedia: ((MediaCommand) -> Bool)?

    private var options = TrackpadOptions.defaults
    /// The one lock guarded input core. Fed by the bridge (MT thread), the click tap (its thread) and main.
    private let input = TrackpadInput(options: .defaults)
    /// Moves windows for a layout tap.
    private let layouts = WindowLayoutMover()
    /// Holds back, swallows and replays clicks while a press is a candidate or armed. Runs only with Accessibility.
    private lazy var clickTap = TrackpadClickTap(input: input, onTrustLost: { [weak self] in self?.trustLost() })
    /// Made on the first start, so nothing loads MultitouchSupport while the feature stays off.
    private var bridge: MultitouchBridge?
    private var running = false
    private var monitors: [Any] = []
    private var tickTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// What the engaged slide changes; nil while no slide is engaged, or when there is nothing it can change.
    private var target: SlideTarget?
    private var lastApplied: Double?
    /// The engaged slide's eased level; nil while no slide with a target is engaged.
    private var slideLevel: TrackpadSlideLevel?
    /// The last level the engaged slide applied, as the system reports it; what the throttle's levels stand for.
    private var lastChange: MediaKeyTap.Change?
    private var throttle = TrackpadOSDThrottle()
    /// Steps the ease and shows throttled levels at 60 Hz while a slide is engaged.
    private var slideTimer: Timer?
    /// Made on the first level shown, so OSD.framework is not loaded while the feature stays off.
    private lazy var osd = OSDPresenter(hud: hud)
    private var pointerDetached = false
    /// A press is armed (between `.arm` and `.disarm` as applied here), and where the pointer was when it armed.
    private var armed = false
    private var armLocation: CGPoint?
    /// Polls Accessibility while running, to start the click tap on a grant and stop it on a revocation.
    private var trustTimer: Timer?
    private var loggedNoTrust = false
    private var loggedTapFailure = false
    private var debugWork: [DispatchWorkItem] = []
    private var loggedUnavailable = false

    /// The watchdog tick; the recognizer drops a candidate whose frames stopped 0.3 s ago and releases a slide whose
    /// frames stopped 1.5 s ago (`TrackpadGestureRecognizer.slideWatchdog`, a default to tune on hardware).
    private static let tickInterval: TimeInterval = 0.1
    private static let slideStepInterval: TimeInterval = 1.0 / 60
    private static let trustInterval: TimeInterval = 2
    /// The debug slide's device key and pressure (above every arm threshold).
    private static let debugDevice = -1
    private static let debugPressure = 600.0
    /// A pointer that moved less than this while armed is not warped back.
    private static let warpTolerance: CGFloat = 0.5
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    init(hud: HUDFeature) {
        self.hud = hud
        // Actions queued on any thread are applied on main, in order, one hop per batch.
        input.onActions = { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.drain() } }
        }
        // Releases decided by the MT thread or main are performed on the tap thread, in decision order.
        let tap = clickTap
        input.onRelease = { tap.performReleases() }
    }

    func syncWithPrefs() {
        options = Prefs.trackpadOptions()
        let wanted = FeatureSwitch.trackpad.isOn && options.anyEnabled
        // Only asked when wanted, so MultitouchSupport is never loaded while the feature is off.
        let want = wanted && MultitouchBridge.isAvailable
        if wanted, !want, !loggedUnavailable {
            loggedUnavailable = true
            Self.log.error("trackpad controls are on but MultitouchSupport is unavailable; doing nothing")
        }
        guard want else {
            // A debug slide started while off is cancelled too, so it never leaves the pointer detached.
            cancelDebugSlide()
            if running { stop() }
            return
        }
        if !running { start() }
        input.update(options: options)
        drain()
    }

    private func start() {
        // A debug slide queued while off must not feed the new gesture.
        cancelDebugSlide()
        running = true
        // A fresh gesture with the current options; anything left from a frame that raced the last stop is let go.
        input.update(options: options)
        input.reset()
        drain()
        // The tap before the bridge, so the first click of the first press is already seen.
        syncClickTap()
        let trust = Timer(timeInterval: Self.trustInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.syncClickTap() }
        }
        RunLoop.main.add(trust, forMode: .common)
        trustTimer = trust
        if bridge == nil {
            let input = input
            let made = MultitouchBridge { device, contacts, time in
                input.frame(device: device, contacts: contacts, time: time)
            }
            made.onRescan = { [weak self] in self?.releaseEverything() }
            bridge = made
        }
        bridge?.start()
        let buttons: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: buttons, handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.buttonDown() }
        }) {
            monitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: buttons, handler: { [weak self] event in
            MainActor.assumeIsolated { self?.buttonDown() }
            return event
        }) {
            monitors.append(monitor)
        }
        // Common modes, so the watchdog still runs while a menu or a drag holds the run loop in tracking mode.
        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        tickTimer = timer
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.willSleep() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.didWake() }
        })
    }

    /// Replays anything the click tap held and removes it, stops the bridge, releases any slide, disarms, stops the
    /// monitors, the timers and the observers, and reattaches the pointer even if nothing was engaged. Safe to call
    /// any number of times (the app calls it again on quit).
    func stop() {
        cancelDebugSlide()
        trustTimer?.invalidate()
        trustTimer = nil
        // Before the bridge: the tap replays what it holds and is removed while frames still describe the press.
        clickTap.stop()
        bridge?.stop()
        input.reset()
        drain()
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors = []
        tickTimer?.invalidate()
        tickTimer = nil
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers = []
        endSlide()
        running = false
    }

    // MARK: Inputs

    private func buttonDown() {
        input.buttonDown()
        drain()
    }

    private func tick() {
        input.tick(now: ProcessInfo.processInfo.systemUptime)
        drain()
        // The pointer is only ever detached while a press is armed or a slide engaged; anything else is a missed
        // disarm or release.
        if pointerDetached, !input.holdsPointer { endSlide() }
    }

    private func willSleep() {
        releaseEverything()
        bridge?.stop()
    }

    private func didWake() {
        guard running else { return }
        bridge?.rescan()
    }

    /// A lift may never arrive (sleep, a device rescan): forget the gesture, replay held clicks, release and disarm.
    private func releaseEverything() {
        input.reset()
        drain()
        endSlide()
    }

    // MARK: Click tap and Accessibility

    /// Runs the click tap exactly while the feature runs and Accessibility is granted. Called on start, every
    /// `trustInterval` while running, and when the tap reports the grant gone.
    private func syncClickTap() {
        guard running else {
            clickTap.stop()
            return
        }
        guard AXIsProcessTrusted() else {
            if clickTap.isRunning { clickTap.stop() }
            if !loggedNoTrust {
                loggedNoTrust = true
                Self.log.info("trackpad clicks are not held: Accessibility not granted")
            }
            return
        }
        guard !clickTap.isRunning else { return }
        if !clickTap.start(), !loggedTapFailure {
            loggedTapFailure = true
            Self.log.error("trackpad click tap could not be created although Accessibility reports trusted")
        }
    }

    /// macOS disabled the tap and Accessibility is no longer granted: remove it; the trust timer starts it again on
    /// a new grant.
    private func trustLost() {
        clickTap.stop()
        syncClickTap()
    }

    // MARK: Actions

    /// Applies every action the input queued, in order. While stopped (a frame that raced `stop()`), nothing is
    /// applied except during a debug slide, and the pointer is reattached.
    private func drain() {
        let actions = input.takeActions()
        guard running || !debugWork.isEmpty else {
            if pointerDetached || armed { endSlide() }
            return
        }
        apply(actions)
    }

    private func apply(_ actions: [TrackpadAction]) {
        for action in actions {
            switch action {
            case .arm:
                armed = true
                armLocation = CGEvent(source: nil)?.location
                detachPointer()
                NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
            case .engage(let edge):
                finishSlide()
                if let begun = begin(edge) {
                    target = begun.target
                    slideLevel = TrackpadSlideLevel(start: begun.start)
                    startSlideTimer()
                }
                // Ungated, only with something to change: with no settable output or display the pointer stays free.
                // Gated, the arm already detached it.
                if target != nil, !armed { detachPointer() }
            case .slide(_, let y):
                let now = ProcessInfo.processInfo.systemUptime
                slideLevel?.follow(y: y, at: now)
                step(now: now)
            case .release:
                finishSlide()
                // An armed press keeps the pointer until it disarms.
                if !armed { reattachPointer() }
            case .disarm:
                disarm()
            case .tap(.topLeft):
                togglePlayPause()
            case .tap(.topRight):
                toggleMute()
            case .layout(let layout):
                layouts.apply(layout)
            }
        }
    }

    /// The one place a slide ends outside the action stream. Idempotent; disarms and always reattaches the pointer.
    private func endSlide() {
        finishSlide()
        disarm()
    }

    /// Ends the engaged slide where it is: stops the timer, shows the level the throttle still held, and forgets the
    /// slide. The level reached stays; a lift during the ease never jumps to the finger's level. Idempotent.
    private func finishSlide() {
        slideTimer?.invalidate()
        slideTimer = nil
        // `finish` also resets the throttle for the next slide.
        if let level = throttle.finish() { showOverlay(level) }
        slideLevel = nil
        lastChange = nil
        target = nil
        lastApplied = nil
    }

    /// Common modes, so the ease still runs while a menu or a drag holds the run loop in tracking mode.
    private func startSlideTimer() {
        slideTimer?.invalidate()
        let timer = Timer(timeInterval: Self.slideStepInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step(now: ProcessInfo.processInfo.systemUptime) }
        }
        RunLoop.main.add(timer, forMode: .common)
        slideTimer = timer
    }

    /// Puts the pointer back where it was when the press armed (if it moved), then reattaches it. Always reattaches.
    private func disarm() {
        if armed, let start = armLocation, let now = CGEvent(source: nil)?.location,
           hypot(now.x - start.x, now.y - start.y) > Self.warpTolerance {
            CGWarpMouseCursorPosition(start)
        }
        armed = false
        armLocation = nil
        // Right after a warp, reattaching also ends the short pause macOS puts on local mouse events.
        reattachPointer()
    }

    /// What an edge changes and its level now, where the ease starts; nil when there is nothing it can change.
    private func begin(_ edge: TrackpadEdge) -> (target: SlideTarget, start: Double)? {
        switch edge {
        case .right:
            guard let device = AudioOutput.defaultDevice(), AudioOutput.canSetVolume(device),
                  let level = AudioOutput.volume(of: device) else { return nil }
            return (.volume(device), Double(level))
        case .left:
            guard let display = Self.brightnessDisplay(), let level = DisplayBrightness.level(of: display) else { return nil }
            return (.brightness(display), Double(level))
        }
    }

    /// The active built-in display, else the main display, whichever first has software brightness.
    private static func brightnessDisplay() -> CGDirectDisplayID? {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count = UInt32(0)
        if CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success,
           let builtIn = ids.prefix(Int(count)).first(where: { CGDisplayIsBuiltin($0) != 0 }),
           DisplayBrightness.canChange(builtIn) {
            return builtIn
        }
        let main = CGMainDisplayID()
        return DisplayBrightness.canChange(main) ? main : nil
    }

    /// Applies the eased level at `now` when it moved a step, notes it with the HUD (so the CoreAudio listener and the
    /// brightness poll skip its echo) and offers it to the throttle; then shows whatever the throttle has due.
    private func step(now: TimeInterval) {
        if let target, let level = slideLevel?.level(at: now),
           TrackpadLevel.shouldApply(previous: lastApplied, next: level),
           let change = write(level, to: target) {
            lastChange = change
            hud.noteIslandChange(change)
            if let shown = throttle.offer(Self.level(of: change), at: now) { showOverlay(shown) }
        }
        if let due = throttle.due(at: now) { showOverlay(due) }
    }

    /// Writes `level` to the slide's output or display; the change as the system then reports it, nil when the write
    /// failed.
    private func write(_ level: Double, to target: SlideTarget) -> MediaKeyTap.Change? {
        let previous = lastApplied ?? slideLevel?.start ?? level
        lastApplied = level
        switch target {
        case let .volume(device):
            guard AudioOutput.setVolume(Float(level), on: device) else { return nil }
            // Like the volume up key: a level rising above 0 unmutes; falling, or reaching 0, does not.
            if TrackpadLevel.shouldUnmute(from: previous, to: level), AudioOutput.isMuted(device),
               AudioOutput.canMute(device) {
                AudioOutput.setMuted(false, on: device)
            }
            return .volume(AudioOutput.volume(of: device) ?? Float(level), muted: AudioOutput.isMuted(device))
        case let .brightness(display):
            guard DisplayBrightness.set(Float(level), on: display) else { return nil }
            // The level the display reports, so the brightness poll's echo check matches what it will read.
            return .brightness(DisplayBrightness.level(of: display) ?? Float(level), display: display)
        }
    }

    private static func level(of change: MediaKeyTap.Change) -> Double {
        switch change {
        case let .volume(level, _), let .brightness(level, _): Double(level)
        }
    }

    /// Shows the slide's last change at `level`, a level the throttle released.
    private func showOverlay(_ level: Double) {
        guard let change = lastChange else { return }
        switch change {
        case let .volume(_, muted):
            osd.show(.volume(Float(level), muted: muted))
        case let .brightness(_, display):
            osd.show(.brightness(Float(level), display: display))
        }
    }

    /// Through Now Playing's bridge when it runs; otherwise the system Play/Pause key, as the keyboard sends it.
    private func togglePlayPause() {
        if sendMedia?(.togglePlayPause) == true { return }
        SystemMediaKey.postPlayPause()
    }

    private func toggleMute() {
        guard let device = AudioOutput.defaultDevice(), AudioOutput.canMute(device) else { return }
        let muted = !AudioOutput.isMuted(device)
        guard AudioOutput.setMuted(muted, on: device) else { return }
        osd.show(.volume(AudioOutput.volume(of: device) ?? 0, muted: muted))
    }

    // MARK: Pointer

    private func detachPointer() {
        CGAssociateMouseAndMouseCursorPosition(0)
        pointerDetached = true
    }

    /// Always reattaches, whether or not this feature detached it.
    private func reattachPointer() {
        CGAssociateMouseAndMouseCursorPosition(1)
        pointerDetached = false
    }

    // MARK: Debug

    /// `island://debug?trackpad=slide&edge=left|right&from=<0..1>&to=<0..1>`: synthetic frames through the input,
    /// landing in the edge at y `from` pressed deep (pressure 600 on every frame, so it arms first), stepping to `to`
    /// over 20 frames 10 ms apart, then lifting, so the overlay, the haptic and the pointer pairing can be checked
    /// without touching a trackpad. `from` and `to` are pad positions (0 bottom, 1 top), so the level ends at
    /// `TrackpadLevel.mapped(y: to)`: `from=0.3&to=0.04` drives it to 0. The 200 ms slide outlasts the ease.
    func debugSlide(edge: TrackpadEdge, from: Double, to: Double) {
        cancelDebugSlide()
        if !running {
            options = Prefs.trackpadOptions()
            input.update(options: options)
            drain()
        }
        let x = edge == .right ? 0.98 : 0.02
        let start = min(max(from.isFinite ? from : 0.5, 0), 1)
        let end = min(max(to.isFinite ? to : start, 0), 1)
        let steps = 20
        var frames: [[TrackpadContact]] = []
        for step in 0...steps {
            let y = start + (end - start) * Double(step) / Double(steps)
            frames.append([TrackpadContact(id: 1, x: x, y: y, size: 8, pressure: Self.debugPressure)])
        }
        frames.append([])
        for (index, contacts) in frames.enumerated() {
            let last = index == frames.count - 1
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.input.frame(device: Self.debugDevice, contacts: contacts,
                                     time: ProcessInfo.processInfo.systemUptime)
                    self.drain()
                    if last { self.debugWork = [] }
                }
            }
            debugWork.append(work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.01 * Double(index), execute: work)
        }
    }

    /// A debug slide cut short never sends its lift, so it is released here.
    private func cancelDebugSlide() {
        guard !debugWork.isEmpty else { return }
        for work in debugWork { work.cancel() }
        debugWork = []
        releaseEverything()
    }
}
