import Foundation

/// One raw MultitouchSupport touch record to a contact, or nil when it is not touching or not on the pad.
public enum TrackpadTouch {
    /// MT states 3 (make touch) and 4 (touching). State 5 (break touch) counts as lifted.
    public static let touchingStates: Set<Int32> = [3, 4]

    /// Pressure that is not finite or is negative reads as 0.
    public static func contact(identifier: Int32, state: Int32, x: Float, y: Float, majorAxis: Float,
                               pressure: Float = 0) -> TrackpadContact? {
        guard touchingStates.contains(state) else { return nil }
        let x = Double(x), y = Double(y)
        guard x.isFinite, y.isFinite, (0...1).contains(x), (0...1).contains(y) else { return nil }
        let size = Double(majorAxis)
        // A size that is not a number cannot be trusted to be a finger, so it counts as a palm and cancels.
        let pressure = Double(pressure)
        return TrackpadContact(id: identifier, x: x, y: y, size: size.isFinite ? size : .infinity,
                               pressure: pressure.isFinite && pressure > 0 ? pressure : 0)
    }
}

/// Every pad's latest contacts as one frame, so an empty frame from one pad is never read as a lift on another.
/// A pad that has sent nothing for longer than the recognizer's slide watchdog is forgotten (unplugged mid touch).
/// Only a frame from another pad can forget one: a single pad's own next frame always replaces its contacts. The
/// window matches the slide watchdog, so a finger held still on one pad (which may send no frames) is not lifted by
/// another pad's frame before the recognizer would release the slide anyway.
public struct TrackpadFrameMerger: Sendable {
    public static let staleAfter: TimeInterval = TrackpadGestureRecognizer.slideWatchdog
    /// How far the reported MT timestamp may sit from the uptime clock before the receive time is used instead.
    public static let clockTolerance: TimeInterval = 1

    private var latest: [Int: (contacts: [TrackpadContact], time: TimeInterval)] = [:]
    /// A small number per pad, in the order pads first spoke, that keeps contact IDs apart across pads.
    private var slots: [Int: Int32] = [:]

    public init() {}

    public mutating func merge(device: Int, contacts: [TrackpadContact], time: TimeInterval) -> TrackpadFrame {
        if slots[device] == nil { slots[device] = Int32(truncatingIfNeeded: slots.count) }
        latest[device] = (contacts, time)
        latest = latest.filter { $0.key == device || time - $0.value.time <= Self.staleAfter }
        var merged: [TrackpadContact] = []
        for key in latest.keys.sorted(by: { (slots[$0] ?? 0) < (slots[$1] ?? 0) }) {
            let slot = slots[key] ?? 0
            for var contact in latest[key]?.contacts ?? [] {
                contact.id = (slot << 16) | (contact.id & 0xFFFF)
                merged.append(contact)
            }
        }
        return TrackpadFrame(contacts: merged, time: time)
    }

    public mutating func reset() {
        latest = [:]
        slots = [:]
    }

    /// The MT timestamp when it agrees with the uptime clock the watchdog ticks on, else the time the frame arrived.
    public static func frameTime(reported: TimeInterval, receivedAt: TimeInterval) -> TimeInterval {
        guard reported.isFinite, abs(reported - receivedAt) <= clockTolerance else { return receivedAt }
        return reported
    }
}
