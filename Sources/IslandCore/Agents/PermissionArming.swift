import Foundation

/// Whether Y, S and N may answer, and in which of Island's windows. Having the keyboard is not enough: an open panel
/// keeps it after the last answer while typing goes on, and macOS can hand it to a panel by itself. So the keys count
/// only after a deliberate act while a prompt waits: a click in that window, or opening it from the menu bar or with a
/// hotkey (audit of 2026-12-22).
public struct PermissionArming: Equatable, Sendable {
    private var window: ObjectIdentifier?

    public init() {}

    public func isArmed(_ window: ObjectIdentifier) -> Bool { self.window == window }

    /// Nothing waiting arms nothing, so the next prompt starts unarmed.
    public mutating func arm(_ window: ObjectIdentifier, waiting queue: PermissionQueue) {
        if queue.front != nil { self.window = window }
    }

    /// One of several answered stays armed, so "1 of 3" takes Y, Y, Y.
    public mutating func queueChanged(to queue: PermissionQueue) {
        if queue.front == nil { window = nil }
    }

    /// That window lost the keyboard or gave it back.
    public mutating func disarm(_ window: ObjectIdentifier) {
        if self.window == window { self.window = nil }
    }

    public mutating func disarm() { window = nil }
}
