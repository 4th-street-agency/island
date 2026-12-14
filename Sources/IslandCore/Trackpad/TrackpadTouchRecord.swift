import Foundation

/// Reads MultitouchSupport's raw touch records by explicit byte offset, so nothing depends on how Swift lays out a
/// struct. The layout is community documented, not Apple's: a 96 byte record with the identifier (Int32) at 16, the
/// state (Int32) at 20, the normalized position (two Floats) at 32 and 36, the pressure (Float) at 52 and the major
/// axis (Float) at 60. Every field is read with `loadUnaligned`, then filtered by `TrackpadTouch`.
public enum TrackpadTouchRecord {
    public static let stride = 96
    public static let identifierOffset = 16
    public static let stateOffset = 20
    public static let xOffset = 32
    public static let yOffset = 36
    public static let pressureOffset = 52
    public static let majorAxisOffset = 60

    /// The touching contacts among the first `count` records in `buffer`. Records that do not fit are not read.
    public static func contacts(in buffer: UnsafeRawBufferPointer, count: Int) -> [TrackpadContact] {
        guard count > 0, buffer.baseAddress != nil else { return [] }
        let records = min(count, buffer.count / stride)
        var contacts: [TrackpadContact] = []
        contacts.reserveCapacity(records)
        for index in 0..<records {
            let base = index * stride
            let contact = TrackpadTouch.contact(
                identifier: buffer.loadUnaligned(fromByteOffset: base + identifierOffset, as: Int32.self),
                state: buffer.loadUnaligned(fromByteOffset: base + stateOffset, as: Int32.self),
                x: buffer.loadUnaligned(fromByteOffset: base + xOffset, as: Float.self),
                y: buffer.loadUnaligned(fromByteOffset: base + yOffset, as: Float.self),
                majorAxis: buffer.loadUnaligned(fromByteOffset: base + majorAxisOffset, as: Float.self),
                pressure: buffer.loadUnaligned(fromByteOffset: base + pressureOffset, as: Float.self))
            if let contact { contacts.append(contact) }
        }
        return contacts
    }

    /// The same for `count` records starting at `start`, the way the frame callback receives them.
    public static func contacts(at start: UnsafeRawPointer, count: Int) -> [TrackpadContact] {
        guard count > 0 else { return [] }
        return contacts(in: UnsafeRawBufferPointer(start: start, count: count * stride), count: count)
    }
}
