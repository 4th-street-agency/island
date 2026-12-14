import Foundation
import IslandCore
import os

/// TEMPORARY diagnostics for the live "no trackpad gesture does anything" bug (2026-12-13). Revert the commit that added
/// this file to remove every trace of it.
///
/// Logs at default level with public values, so `log stream` shows it without `--info`:
/// - one summary line at most every 2 s, only when something other than the watchdog tick changed, with counters
///   since the previous summary;
/// - one line per recognizer state change, with what caused it and the first contact;
/// - one line per device at bridge start, per merger slot assignment, and per start, stop, rescan, sleep and wake.
/// Never one line per frame. Thread safe: the bridge calls in from the MultitouchSupport thread.
final class TrackpadDiagnostics: @unchecked Sendable {
    static let shared = TrackpadDiagnostics()

    enum Drop { case badCount, noBridge, inactiveDevice, staleRun, bridgeNotRunning, featureNotRunning }

    private struct Device {
        var label: String
        var frames = 0
        var records = 0
        var withContacts = 0
        var maxContacts = 0
    }

    private let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")
    private let lock = NSLock()
    private static let interval: TimeInterval = 2

    // Everything below is guarded by `lock`.
    private var devices: [Int: Device] = [:]
    private var deviceOrder: [Int] = []
    private var slots: [Int] = []
    private var drops: [String: Int] = [:]
    private var delivered = 0
    private var maxHop: TimeInterval = 0
    private var handled = 0
    private var merged = [0, 0, 0]
    private var palmFrames = 0
    private var buttonDowns = 0
    private var engages = 0
    private var slides = 0
    private var releases = 0
    private var taps = 0
    private var tickReleases = 0
    private var ticks = 0
    private var maxTickGap: TimeInterval = 0
    private var lastTick: TimeInterval?
    private var syncs = 0
    private var options = "unset"
    private var state = "idle"
    private var changed = false
    private var timer: DispatchSourceTimer?

    private init() {}

    // MARK: Bridge (MultitouchSupport thread and main)

    /// A device in MultitouchSupport's list at bridge start. `picked` is false for a skipped Magic Mouse.
    func listed(device key: Int, index: Int, family: Int32?, dims: String, picked: Bool) {
        let label = "#\(index) fam \(family.map(String.init) ?? "?") \(dims)"
        lock.withLock {
            if devices[key] == nil { deviceOrder.append(key) }
            devices[key, default: Device(label: label)].label = label
        }
        note("device \(label) key \(String(key, radix: 16)) \(picked ? "picked" : "skipped (mouse family)")")
        startTimer()
    }

    func started(device key: Int, status: Int32) {
        note("device \(label(key)) start status \(status)")
    }

    /// Every frame callback, before any guard.
    func frame(device key: Int, records: Int32) {
        lock.withLock {
            if devices[key] == nil {
                deviceOrder.append(key)
                devices[key] = Device(label: "unlisted \(String(key, radix: 16))")
            }
            devices[key]?.frames += 1
            devices[key]?.records += Int(max(records, 0))
            changed = true
        }
    }

    /// The touching contacts decoded from a frame that passed the bridge's guards.
    func decoded(device key: Int, contacts: Int) {
        lock.withLock {
            guard contacts > 0, var device = devices[key] else { return }
            device.withContacts += 1
            device.maxContacts = max(device.maxContacts, contacts)
            devices[key] = device
        }
    }

    func dropped(_ drop: Drop) {
        lock.withLock {
            drops["\(drop)", default: 0] += 1
            changed = true
        }
    }

    /// Main queue latency from the frame callback to the main actor.
    func hop(_ seconds: TimeInterval) {
        lock.withLock { maxHop = max(maxHop, seconds) }
    }

    /// A frame about to be merged. Mirrors `TrackpadFrameMerger`'s slot numbering (order of first merge since reset).
    func merging(device key: Int) {
        let assigned: Int? = lock.withLock {
            delivered += 1
            guard !slots.contains(key) else { return nil }
            slots.append(key)
            return slots.count - 1
        }
        if let assigned { note("merger slot \(assigned) = device \(label(key))") }
    }

    func mergerReset() {
        lock.withLock { slots = [] }
    }

    // MARK: Feature (main)

    func handled(_ frame: TrackpadFrame) {
        lock.withLock {
            handled += 1
            merged[min(frame.contacts.count, 2)] += 1
            if frame.contacts.contains(where: { $0.size > TrackpadGestureRecognizer.palmSize }) { palmFrames += 1 }
            changed = true
        }
    }

    func buttonDown() {
        lock.withLock {
            buttonDowns += 1
            changed = true
        }
    }

    func tick(now: TimeInterval) {
        lock.withLock {
            ticks += 1
            if let lastTick { maxTickGap = max(maxTickGap, now - lastTick) }
            lastTick = now
        }
    }

    func tickReleased() {
        lock.withLock {
            tickReleases += 1
            changed = true
        }
    }

    func actions(_ actions: [TrackpadAction]) {
        guard !actions.isEmpty else { return }
        lock.withLock {
            for action in actions {
                switch action {
                case .engage: engages += 1
                case .slide: slides += 1
                case .release: releases += 1
                case .tap: taps += 1
                }
            }
            changed = true
        }
    }

    func synced(options o: TrackpadOptions, featureOn: Bool) {
        let text = "featureOn=\(featureOn ? 1 : 0) vol=\(o.volume ? 1 : 0) bri=\(o.brightness ? 1 : 0) "
            + "tapPP=\(o.tapPlayPause ? 1 : 0) tapMute=\(o.tapMute ? 1 : 0) "
            + String(format: "sens=%.2f width=%.3f", o.sensitivity, o.edgeWidth)
        lock.withLock {
            syncs += 1
            options = text
            changed = true
        }
        startTimer()
    }

    /// Logs a state change since the last observation. `frame` is the frame that caused it, when one did.
    func observe(state now: String, trigger: String, frame: TrackpadFrame? = nil) {
        let before: String? = lock.withLock {
            guard now != state else { return nil }
            let old = state
            state = now
            changed = true
            return old
        }
        guard let before else { return }
        var line = "transition \(before) -> \(now) via \(trigger)"
        if let frame {
            line += " | contacts=\(frame.contacts.count)"
            if let first = frame.contacts.first {
                line += " first slot=\(first.id >> 16) id=\(first.id & 0xFFFF) "
                    + String(format: "x=%.3f y=%.3f size=%.1f", first.x, first.y, first.size)
            }
        }
        note(line)
    }

    func event(_ text: String) {
        note(text)
        startTimer()
    }

    // MARK: Output

    private func label(_ key: Int) -> String {
        lock.withLock { devices[key]?.label ?? "unlisted \(String(key, radix: 16))" }
    }

    private func note(_ text: String) {
        log.notice("trackpad diag \(text, privacy: .public)")
    }

    private func startTimer() {
        let made: DispatchSourceTimer? = lock.withLock {
            guard timer == nil else { return nil }
            let source = DispatchSource.makeTimerSource(queue: .main)
            timer = source
            return source
        }
        guard let made else { return }
        made.schedule(deadline: .now() + Self.interval, repeating: Self.interval)
        made.setEventHandler { [weak self] in self?.flush() }
        made.resume()
    }

    private func flush() {
        let line: String? = lock.withLock {
            defer { resetCounters() }
            guard changed else { return nil }
            var parts: [String] = []
            for key in deviceOrder {
                guard let d = devices[key] else { continue }
                parts.append("dev \(d.label): frames=\(d.frames) records=\(d.records) withContacts=\(d.withContacts) "
                    + "maxContacts=\(d.maxContacts)")
            }
            let dropText = drops.isEmpty ? "none" : drops.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }
                .joined(separator: " ")
            parts.append("drops \(dropText)")
            parts.append("delivered=\(delivered) " + String(format: "maxHop=%.0fms", maxHop * 1000))
            parts.append("handled=\(handled) merged0=\(merged[0]) merged1=\(merged[1]) merged2+=\(merged[2]) "
                + "palmFrames=\(palmFrames)")
            parts.append("buttonDowns=\(buttonDowns)")
            parts.append("engage=\(engages) slide=\(slides) release=\(releases) tap=\(taps) tickRelease=\(tickReleases)")
            parts.append("ticks=\(ticks) " + String(format: "maxTickGap=%.0fms", maxTickGap * 1000))
            parts.append("syncWithPrefs=\(syncs) options \(options)")
            parts.append("state=\(state)")
            return parts.joined(separator: " | ")
        }
        if let line { note("summary \(line)") }
    }

    /// Called with `lock` held.
    private func resetCounters() {
        for key in deviceOrder {
            devices[key]?.frames = 0
            devices[key]?.records = 0
            devices[key]?.withContacts = 0
            devices[key]?.maxContacts = 0
        }
        drops = [:]
        delivered = 0
        maxHop = 0
        handled = 0
        merged = [0, 0, 0]
        palmFrames = 0
        buttonDowns = 0
        engages = 0
        slides = 0
        releases = 0
        taps = 0
        tickReleases = 0
        ticks = 0
        maxTickGap = 0
        syncs = 0
        changed = false
    }
}
