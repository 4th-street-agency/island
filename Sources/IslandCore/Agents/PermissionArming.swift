import Foundation

/// Whether Y, S and N may answer: in one window, for one prompt (Isaac 2026-12-28, "option a": only after a click on the
/// prompt card itself, or opening it from the menu bar). Having the keyboard is not enough: a click anywhere in Island
/// takes it, an open panel keeps it after the last answer, and macOS can hand it over by itself.
///
/// Off is the default. The arming names its prompt, so another one in front is never armed, even if nobody said that it
/// changed; only a key answer carries it on, so "1 of 3" takes Y, Y, Y. Every press in Island disarms before a view
/// sees it (`PermissionPrompts`), so no click has to be listed here as one that does not count.
public struct PermissionArming: Equatable, Sendable {
    private struct Armed: Equatable, Sendable {
        let window: ObjectIdentifier
        let prompt: String
    }

    private var armed: Armed?

    public init() {}

    public func isArmed(_ window: ObjectIdentifier, for front: PendingPermission?) -> Bool {
        guard let armed, let front else { return false }
        return armed.window == window && armed.prompt == front.id
    }

    /// The card of `prompt` was clicked or opened in `window`. Does nothing for one that is not in front.
    public mutating func arm(_ window: ObjectIdentifier, for prompt: String, in queue: PermissionQueue) {
        if queue.front?.id == prompt { armed = Armed(window: window, prompt: prompt) }
    }

    /// `byKey`: a key answered the front prompt, so the next one is armed as it was.
    public mutating func queueChanged(to queue: PermissionQueue, byKey: Bool) {
        guard let armed, armed.prompt != queue.front?.id else { return }
        self.armed = byKey ? queue.front.map { Armed(window: armed.window, prompt: $0.id) } : nil
    }

    /// That window lost the keyboard or gave it back.
    public mutating func disarm(_ window: ObjectIdentifier) {
        if armed?.window == window { armed = nil }
    }

    public mutating func disarm() { armed = nil }
}
