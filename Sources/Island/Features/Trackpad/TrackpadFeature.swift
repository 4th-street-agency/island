import AppKit
import CoreAudio
import CoreGraphics
import Foundation
import IslandCore
import os

/// Trackpad edge controls: one finger along the right edge sets the output volume, along the left edge the
/// brightness, and optional corner taps toggle Play/Pause and Mute, with the island's HUD showing the result.
/// Frames from `MultitouchBridge` go through `TrackpadGestureRecognizer`, and every action is applied in `apply(_:)`.
/// While a slide that has something to change owns the finger, the pointer is detached; a slide with no settable
/// output or display leaves the pointer alone. Every way a slide can end (lift, cancel, second contact, button down,
/// watchdog, settings change, feature off, sleep, device rescan, `stop()`, app quit) runs `endSlide()`, which always
/// reattaches it.
@MainActor
final class TrackpadFeature: IslandFeature {
    private enum SlideTarget {
        case volume(AudioObjectID, start: Double)
        case brightness(CGDirectDisplayID, start: Double)
    }

    private let hud: HUDFeature
    /// Set by `AppModel` to `MediaFeature.send`; false when Now Playing's bridge could not take the command.
    var sendMedia: ((MediaCommand) -> Bool)?

    private var options = TrackpadOptions.defaults
    private var recognizer = TrackpadGestureRecognizer(options: .defaults)
    /// Made on the first start, so nothing loads MultitouchSupport while the feature stays off.
    private var bridge: MultitouchBridge?
    private var running = false
    private var monitors: [Any] = []
    private var tickTimer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// What the engaged slide changes; nil while no slide is engaged, or when there is nothing it can change.
    private var target: SlideTarget?
    private var lastApplied: Double?
    private var pointerDetached = false
    private var debugWork: [DispatchWorkItem] = []
    private var loggedUnavailable = false

    /// The watchdog tick; the recognizer drops a candidate whose frames stopped 0.3 s ago and releases a slide whose
    /// frames stopped 1.5 s ago (`TrackpadGestureRecognizer.slideWatchdog`, a default to tune on hardware).
    private static let tickInterval: TimeInterval = 0.1
    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    init(hud: HUDFeature) {
        self.hud = hud
    }

    func syncWithPrefs() {
        options = Prefs.trackpadOptions()
        TrackpadDiagnostics.shared.synced(options: options, featureOn: FeatureSwitch.trackpad.isOn)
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
        apply(diagnosed("options update") { $0.update(options: options) })
    }

    private func start() {
        // A debug slide queued while off must not feed the new recognizer.
        cancelDebugSlide()
        running = true
        TrackpadDiagnostics.shared.event("feature start")
        recognizer = TrackpadGestureRecognizer(options: options)
        TrackpadDiagnostics.shared.observe(state: recognizer.stateName, trigger: "feature start (new recognizer)")
        if bridge == nil {
            let made = MultitouchBridge { [weak self] frame in self?.handle(frame) }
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

    /// Releases any slide, stops the bridge, the monitors, the timer and the observers, and reattaches the pointer
    /// even if nothing was engaged. Safe to call any number of times (the app calls it again on quit).
    func stop() {
        cancelDebugSlide()
        TrackpadDiagnostics.shared.event("feature stop")
        apply(diagnosed("feature stop") { $0.reset() })
        bridge?.stop()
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

    private func handle(_ frame: TrackpadFrame) {
        guard running else { TrackpadDiagnostics.shared.dropped(.featureNotRunning); return }
        TrackpadDiagnostics.shared.handled(frame)
        apply(diagnosed("frame", frame) { $0.handle(frame) })
    }

    private func buttonDown() {
        TrackpadDiagnostics.shared.buttonDown()
        apply(diagnosed("button down") { $0.buttonDown() })
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        TrackpadDiagnostics.shared.tick(now: now)
        let actions = diagnosed("watchdog tick") { $0.tick(now: now) }
        if actions.contains(.release) { TrackpadDiagnostics.shared.tickReleased() }
        apply(actions)
        // The pointer is only ever detached while a slide is engaged; anything else is a missed release.
        if pointerDetached, !recognizer.isSliding { endSlide() }
    }

    private func willSleep() {
        TrackpadDiagnostics.shared.event("will sleep")
        releaseEverything()
        bridge?.stop()
    }

    private func didWake() {
        TrackpadDiagnostics.shared.event("did wake (running: \(running))")
        guard running else { return }
        bridge?.rescan()
    }

    /// A lift may never arrive (sleep, a device rescan): forget the gesture and release.
    private func releaseEverything() {
        apply(diagnosed("release everything (rescan, sleep or debug cancel)") { $0.reset() })
        endSlide()
    }

    /// TEMPORARY diagnostics: runs one recognizer call and logs any state change with its cause. A change made by a
    /// call that is not wrapped (the debug slide) is logged first, as "elsewhere".
    private func diagnosed(_ trigger: String, _ frame: TrackpadFrame? = nil,
                           _ call: (inout TrackpadGestureRecognizer) -> [TrackpadAction]) -> [TrackpadAction] {
        TrackpadDiagnostics.shared.observe(state: recognizer.stateName, trigger: "elsewhere (debug slide)")
        let actions = call(&recognizer)
        TrackpadDiagnostics.shared.observe(state: recognizer.stateName, trigger: trigger, frame: frame)
        return actions
    }

    // MARK: Actions

    private func apply(_ actions: [TrackpadAction]) {
        TrackpadDiagnostics.shared.actions(actions)
        for action in actions {
            switch action {
            case .engage(let edge):
                target = begin(edge)
                lastApplied = nil
                // Only with something to change: with no settable output or display the pointer stays free, and the
                // release (which always reattaches) is harmless.
                if target != nil { detachPointer() }
            case .slide(_, let travel):
                slide(travel: travel)
            case .release:
                endSlide()
            case .tap(.topLeft):
                togglePlayPause()
            case .tap(.topRight):
                toggleMute()
            }
        }
    }

    /// The one place a slide ends. Idempotent, and always reattaches the pointer.
    private func endSlide() {
        target = nil
        lastApplied = nil
        reattachPointer()
    }

    private func begin(_ edge: TrackpadEdge) -> SlideTarget? {
        switch edge {
        case .right:
            guard let device = AudioOutput.defaultDevice(), AudioOutput.canSetVolume(device),
                  let level = AudioOutput.volume(of: device) else { return nil }
            return .volume(device, start: Double(level))
        case .left:
            guard let display = Self.brightnessDisplay(), let level = DisplayBrightness.level(of: display) else { return nil }
            return .brightness(display, start: Double(level))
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

    private func slide(travel: Double) {
        guard let target else { return }
        switch target {
        case let .volume(device, start):
            let level = TrackpadLevel.level(start: start, travel: travel, sensitivity: options.sensitivity)
            guard TrackpadLevel.shouldApply(previous: lastApplied, next: level) else { return }
            lastApplied = level
            guard AudioOutput.setVolume(Float(level), on: device) else { return }
            // Like the volume up key: sliding up above 0 unmutes; sliding down, or to 0, does not.
            if travel > 0, level > 0, AudioOutput.isMuted(device), AudioOutput.canMute(device) {
                AudioOutput.setMuted(false, on: device)
            }
            let shown = AudioOutput.volume(of: device) ?? Float(level)
            hud.showIslandChange(.volume(shown, muted: AudioOutput.isMuted(device)))
        case let .brightness(display, start):
            let level = TrackpadLevel.level(start: start, travel: travel, sensitivity: options.sensitivity)
            guard TrackpadLevel.shouldApply(previous: lastApplied, next: level) else { return }
            lastApplied = level
            guard DisplayBrightness.set(Float(level), on: display) else { return }
            // The level the display reports, so the brightness poll's echo check matches what it will read.
            let shown = DisplayBrightness.level(of: display) ?? Float(level)
            hud.showIslandChange(.brightness(shown, display: display))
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
        hud.showIslandChange(.volume(AudioOutput.volume(of: device) ?? 0, muted: muted))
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

    /// `island://debug?trackpad=slide&edge=left|right&from=<0..1>&to=<0..1>`: synthetic frames through the recognizer,
    /// landing in the edge at y `from`, stepping to `to` over 20 frames 10 ms apart, then lifting, so the HUD and the
    /// pointer pairing can be checked without touching a trackpad.
    func debugSlide(edge: TrackpadEdge, from: Double, to: Double) {
        cancelDebugSlide()
        if !running {
            options = Prefs.trackpadOptions()
            apply(recognizer.update(options: options))
        }
        let x = edge == .right ? 0.98 : 0.02
        let start = min(max(from.isFinite ? from : 0.5, TrackpadEdgeZones.endDeadZone), 1 - TrackpadEdgeZones.endDeadZone)
        let end = min(max(to.isFinite ? to : start, 0), 1)
        let steps = 20
        var frames: [[TrackpadContact]] = []
        for step in 0...steps {
            let y = start + (end - start) * Double(step) / Double(steps)
            frames.append([TrackpadContact(id: 1, x: x, y: y, size: 8)])
        }
        frames.append([])
        for (index, contacts) in frames.enumerated() {
            let last = index == frames.count - 1
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.apply(self.recognizer.handle(TrackpadFrame(contacts: contacts, time: ProcessInfo.processInfo.systemUptime)))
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
