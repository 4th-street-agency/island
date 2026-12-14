import Foundation
import IslandCore

/// One lock around one `TrackpadInputCore`, fed by three threads: the MultitouchSupport thread (frames), the click
/// tap's thread (pointer events, the hold deadline, flushes) and main (tick, settings, reset, button down, draining).
/// Each method only changes the core under the lock: no I/O, no waiting, no thread hops while it is held, so neither
/// the MT thread nor the tap thread ever waits on main.
///
/// Two ordered queues come out of it. Recognizer actions queue for main, and `onActions` is called (outside the lock)
/// when that queue goes from empty to not empty, so a burst of frames costs one hop. Hold releases queue for the tap,
/// in the order they were decided whichever thread decided them; the tap performs them only on its own thread and
/// only from this queue, so a drop decided on the MT thread can never be overtaken by a replay decided on the tap
/// thread. `onRelease` is called (outside the lock) when a release was queued off the tap thread; the tap thread
/// drains the queue itself after each of its own calls.
final class TrackpadInput: @unchecked Sendable {
    private let lock = NSLock()
    // Guarded by `lock`.
    private var core: TrackpadInputCore
    private var actions: [TrackpadAction] = []
    private var releases: [TrackpadHoldRelease] = []
    private var actionsHandler: (@Sendable () -> Void)?
    private var releaseHandler: (@Sendable () -> Void)?

    init(options: TrackpadOptions) {
        core = TrackpadInputCore(options: options)
    }

    /// Called outside the lock, on whichever thread queued the first action of a batch.
    var onActions: (@Sendable () -> Void)? {
        get { lock.withLock { actionsHandler } }
        set { lock.withLock { actionsHandler = newValue } }
    }

    /// Called outside the lock when a release was queued by the MT thread or main.
    var onRelease: (@Sendable () -> Void)? {
        get { lock.withLock { releaseHandler } }
        set { lock.withLock { releaseHandler = newValue } }
    }

    // MARK: MultitouchSupport thread and main

    func frame(device: Int, contacts: [TrackpadContact], time: TimeInterval) {
        change { $0.frame(device: device, contacts: contacts, time: time) }
    }

    func tick(now: TimeInterval) {
        change { $0.tick(now: now) }
    }

    func update(options: TrackpadOptions) {
        change { $0.update(options: options) }
    }

    func reset() {
        change { $0.reset() }
    }

    func buttonDown() {
        change { $0.buttonDown() }
    }

    // MARK: Tap thread (the caller drains `takeReleases()` afterwards)

    func pointer(_ kind: TrackpadPointerEvent, at time: TimeInterval) -> TrackpadEventVerdict {
        lock.withLock {
            let (verdict, release) = core.pointer(kind, at: time)
            if let release { releases.append(release) }
            return verdict
        }
    }

    func expireHold(now: TimeInterval) {
        lock.withLock {
            if let release = core.expireHold(now: now) { releases.append(release) }
        }
    }

    func flushHold() {
        lock.withLock {
            if let release = core.flushHold() { releases.append(release) }
        }
    }

    func replayed(through number: UInt64) {
        lock.withLock { core.replayed(through: number) }
    }

    /// Every queued release, oldest first.
    func takeReleases() -> [TrackpadHoldRelease] {
        lock.withLock {
            defer { releases = [] }
            return releases
        }
    }

    var holdDeadline: TimeInterval? { lock.withLock { core.holdDeadline } }

    // MARK: Main

    /// Every queued action, oldest first.
    func takeActions() -> [TrackpadAction] {
        lock.withLock {
            defer { actions = [] }
            return actions
        }
    }

    /// A press is armed or a slide engaged, so the pointer should be detached.
    var holdsPointer: Bool { lock.withLock { core.holdsPointer } }

    // MARK: Private

    private func change(_ body: (inout TrackpadInputCore) -> TrackpadHoldRelease?) {
        let (actionsHandler, releaseHandler): ((@Sendable () -> Void)?, (@Sendable () -> Void)?) = lock.withLock {
            let release = body(&core)
            let wasEmpty = actions.isEmpty
            actions += core.takeActions()
            if let release { releases.append(release) }
            return (wasEmpty && !actions.isEmpty ? self.actionsHandler : nil,
                    release != nil ? self.releaseHandler : nil)
        }
        actionsHandler?()
        releaseHandler?()
    }
}
