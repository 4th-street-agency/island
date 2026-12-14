import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import IslandCore
import os

/// Holds back, swallows and replays left and right clicks for the trackpad force gate, so a deep press never clicks
/// the app under the pointer and an ordinary click near an edge (or a two finger right click) still lands, in order.
/// Needs Accessibility.
///
/// A session level event tap on its own thread and run loop, the way `MediaKeyTap` runs. For each event the callback
/// asks `TrackpadInput` for a verdict (pass, swallow, or hold under a number) and keeps a copy of every held event.
/// Releases (replay or drop "through number N") are performed only on this thread, from the input's ordered queue:
/// after each callback, when the hold deadline timer fires, and in a block `performReleases()` schedules when the MT
/// thread or main decided one. Replays are posted at the session tap with `replayMarker` in `eventSourceUserData`,
/// and the callback passes marked events straight through.
///
/// Pairing backstop, per button: a run only swallows an up when it swallowed (or dropped) that button's down itself,
/// so a down delivered before the tap started, or one that slipped through, always gets its up. Nothing here touches
/// UI.
final class TrackpadClickTap: @unchecked Sendable {
    /// "ISLD", set on every replayed event.
    static let replayMarker: Int64 = 0x49534C44

    /// NSEvent type 34 (pressure). CGEventType has no case for it.
    private static let pressureType: UInt32 = 34
    private static let mask: CGEventMask = [
        CGEventType.leftMouseDown.rawValue, CGEventType.leftMouseUp.rawValue, CGEventType.mouseMoved.rawValue,
        CGEventType.leftMouseDragged.rawValue, CGEventType.rightMouseDown.rawValue, CGEventType.rightMouseUp.rawValue,
        CGEventType.rightMouseDragged.rawValue, pressureType,
    ].reduce(CGEventMask(0)) { $0 | CGEventMask(1) << CGEventMask($1) }
    /// The deadline timer repeats this rarely, so in practice it only fires on the dates it is given.
    private static let idleInterval: CFTimeInterval = 1_000_000
    /// How long `stop()` waits for the tap thread to replay what it held before tearing down.
    private static let stopWait: TimeInterval = 0.5

    private static let log = Logger(subsystem: "com.4thstreet.island", category: "trackpad")

    private let input: TrackpadInput
    private let onTrustLost: @MainActor () -> Void
    private let lock = NSLock()
    /// The current run's port, run loop and state; nil while stopped. Guarded by `lock`.
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private var current: Run?

    private enum Button { case left, right }

    /// One tap run. Made on its own thread and touched only there, so a stop then start never shares held copies
    /// with a callback still finishing on the old thread.
    private final class Run: @unchecked Sendable {
        let owner: TrackpadClickTap
        var port: CFMachPort?
        var timer: CFRunLoopTimer?
        /// The hold deadline the timer is aimed at; nil while it idles.
        var aimedAt: TimeInterval?
        /// Held copies in number order (numbers only grow).
        var held: [(number: UInt64, kind: TrackpadPointerEvent, event: CGEvent)] = []
        /// This run swallowed or dropped the last left (right) down and has not yet seen its up.
        var swallowedLeftDown = false
        var swallowedRightDown = false
        var loggedUnpaired = false

        init(owner: TrackpadClickTap) {
            self.owner = owner
        }

        func swallowedDown(_ button: Button) -> Bool {
            button == .left ? swallowedLeftDown : swallowedRightDown
        }

        func setSwallowedDown(_ button: Button, _ value: Bool) {
            if button == .left { swallowedLeftDown = value } else { swallowedRightDown = value }
        }
    }

    init(input: TrackpadInput, onTrustLost: @escaping @MainActor () -> Void) {
        self.input = input
        self.onTrustLost = onTrustLost
    }

    var isRunning: Bool { lock.withLock { tap != nil } }

    /// Creates the tap on a new thread, or re-enables the current one if macOS disabled it. Returns false when macOS
    /// refuses the tap (Accessibility not granted).
    @discardableResult
    func start() -> Bool {
        if let port = lock.withLock({ tap }) {
            if !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) }
            return true
        }
        let ready = DispatchSemaphore(value: 0)
        var created = false
        let thread = Thread { [self] in
            let run = Run(owner: self)
            let callback: CGEventTapCallBack = { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let run = Unmanaged<Run>.fromOpaque(refcon).takeUnretainedValue()
                return run.owner.handle(type: type, event: event, run: run)
            }
            guard let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: Self.mask, callback: callback, userInfo: Unmanaged.passUnretained(run).toOpaque())
            else { ready.signal(); return }
            guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else {
                CFMachPortInvalidate(port)
                ready.signal()
                return
            }
            run.port = port
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            let timer = CFRunLoopTimerCreateWithHandler(
                kCFAllocatorDefault, CFAbsoluteTimeGetCurrent() + Self.idleInterval, Self.idleInterval, 0, 0
            ) { [weak run] _ in
                guard let run else { return }
                // A repeating timer re-aims itself a full interval out after firing; forget the aim so drain re-aims.
                run.aimedAt = nil
                run.owner.input.expireHold(now: ProcessInfo.processInfo.systemUptime)
                run.owner.drain(run)
            }
            run.timer = timer
            if let timer { CFRunLoopAddTimer(loop, timer, .commonModes) }
            lock.withLock {
                tap = port
                runLoop = loop
                current = run
            }
            created = true
            ready.signal()
            // Callbacks, timer fires and performed blocks for this run arrive only inside this call, on this thread.
            withExtendedLifetime(run) { CFRunLoopRun() }
        }
        thread.name = "Island trackpad clicks"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return created
    }

    /// Replays anything held, then removes the tap. Waits briefly for the tap thread so the replay is posted before
    /// the app quits. A swallowed down still outstanding leaves its up to pass after the tap is gone (harmless).
    func stop() {
        let (port, loop, run): (CFMachPort?, CFRunLoop?, Run?) = lock.withLock {
            defer { tap = nil; runLoop = nil; current = nil }
            return (tap, runLoop, current)
        }
        guard let port, let loop, let run else { return }
        let done = DispatchSemaphore(value: 0)
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in
            input.flushHold()
            drain(run)
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
            if let timer = run.timer { CFRunLoopTimerInvalidate(timer) }
            CFRunLoopStop(loop)
            done.signal()
        }
        CFRunLoopWakeUp(loop)
        if done.wait(timeout: .now() + Self.stopWait) == .timedOut {
            Self.log.error("trackpad click tap did not stop in time")
        }
    }

    /// Performs, on the tap thread, every release the input has queued (the MT thread or main decided one). Without
    /// a running tap the queue is left alone: a stop in progress drains it in its last block, and a release left after
    /// that names only numbers no later run holds, so the next run performs it as a no op.
    func performReleases() {
        let (loop, run): (CFRunLoop?, Run?) = lock.withLock { (runLoop, current) }
        guard let loop, let run else { return }
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [self] in drain(run) }
        CFRunLoopWakeUp(loop)
    }

    // MARK: Tap thread

    private func handle(type: CGEventType, event: CGEvent, run: Run) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if AXIsProcessTrusted() {
                if let port = run.port, isCurrent(run) { CGEvent.tapEnable(tap: port, enable: true) }
                // Events went past while the tap was off, so nothing held can wait for its partner.
                input.flushHold()
                drain(run)
            } else {
                // Accessibility was revoked: TrackpadFeature stops the tap and polls for the grant again.
                let onTrustLost = onTrustLost
                DispatchQueue.main.async { MainActor.assumeIsolated { onTrustLost() } }
            }
            return Unmanaged.passUnretained(event)
        }
        if event.getIntegerValueField(.eventSourceUserData) == Self.replayMarker {
            return Unmanaged.passUnretained(event)
        }
        guard let kind = Self.kind(of: type) else { return Unmanaged.passUnretained(event) }
        let verdict = input.pointer(kind, at: ProcessInfo.processInfo.systemUptime)
        var result: Unmanaged<CGEvent>?
        switch verdict {
        case .pass:
            delivered(kind, run: run)
            result = Unmanaged.passUnretained(event)
        case .swallow:
            if let click = Self.click(kind), !click.down, !run.swallowedDown(click.button) {
                // The down of this up was not swallowed by this run: deliver the up rather than strand the down.
                unpaired(run)
                delivered(kind, run: run)
                result = Unmanaged.passUnretained(event)
            } else {
                if let click = Self.click(kind) { run.setSwallowedDown(click.button, click.down) }
                result = nil
            }
        case .hold(let number):
            if let copy = event.copy() {
                run.held.append((number, kind, copy))
                result = nil
            } else {
                // Without a copy it cannot be held: let it through now rather than lose it.
                delivered(kind, run: run)
                result = Unmanaged.passUnretained(event)
            }
        }
        drain(run)
        return result
    }

    /// Performs every queued release in order, then aims the deadline timer at the next deadline.
    private func drain(_ run: Run) {
        for release in input.takeReleases() {
            switch release {
            case .replay(let through):
                for copy in take(through: through, from: run) { post(copy.event, kind: copy.kind, run: run) }
                input.replayed(through: through)
            case .drop(let through):
                for copy in take(through: through, from: run) {
                    guard let click = Self.click(copy.kind) else { continue }
                    if click.down {
                        run.setSwallowedDown(click.button, true)
                    } else if !run.swallowedDown(click.button) {
                        unpaired(run)
                        post(copy.event, kind: copy.kind, run: run)
                    } else {
                        run.setSwallowedDown(click.button, false)
                    }
                }
            }
        }
        aimTimer(run)
    }

    private func take(through number: UInt64, from run: Run) -> [(number: UInt64, kind: TrackpadPointerEvent, event: CGEvent)] {
        let count = run.held.prefix { $0.number <= number }.count
        let taken = Array(run.held.prefix(count))
        run.held.removeFirst(count)
        return taken
    }

    private func post(_ event: CGEvent, kind: TrackpadPointerEvent, run: Run) {
        event.setIntegerValueField(.eventSourceUserData, value: Self.replayMarker)
        event.post(tap: .cgSessionEventTap)
        delivered(kind, run: run)
    }

    private func delivered(_ kind: TrackpadPointerEvent, run: Run) {
        if let click = Self.click(kind) { run.setSwallowedDown(click.button, false) }
    }

    private func unpaired(_ run: Run) {
        guard !run.loggedUnpaired else { return }
        run.loggedUnpaired = true
        Self.log.info("trackpad click tap delivered an up whose down it did not swallow")
    }

    /// Aims the timer at the hold deadline (an uptime) or idles it. Only touched when the deadline changes.
    private func aimTimer(_ run: Run) {
        guard let timer = run.timer else { return }
        let deadline = input.holdDeadline
        guard deadline != run.aimedAt else { return }
        run.aimedAt = deadline
        let wait = deadline.map { max(0, $0 - ProcessInfo.processInfo.systemUptime) } ?? Self.idleInterval
        CFRunLoopTimerSetNextFireDate(timer, CFAbsoluteTimeGetCurrent() + wait)
    }

    private static func kind(of type: CGEventType) -> TrackpadPointerEvent? {
        switch type {
        case .leftMouseDown: return .leftDown
        case .leftMouseUp: return .leftUp
        case .mouseMoved: return .moved
        case .leftMouseDragged: return .dragged
        case .rightMouseDown: return .rightDown
        case .rightMouseUp: return .rightUp
        case .rightMouseDragged: return .rightDragged
        default: return type.rawValue == pressureType ? .pressure : nil
        }
    }

    /// The button of a down or an up, and which of the two it is; nil for every other kind.
    private static func click(_ kind: TrackpadPointerEvent) -> (button: Button, down: Bool)? {
        switch kind {
        case .leftDown: return (.left, true)
        case .leftUp: return (.left, false)
        case .rightDown: return (.right, true)
        case .rightUp: return (.right, false)
        default: return nil
        }
    }

    /// False for a run that was stopped (or replaced) while one of its callbacks was still finishing.
    private func isCurrent(_ run: Run) -> Bool {
        lock.withLock { tap != nil && tap === run.port }
    }
}
