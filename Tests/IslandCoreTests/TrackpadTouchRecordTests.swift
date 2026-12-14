import Foundation
import Testing
@testable import IslandCore

@Suite("Trackpad touch record") struct TrackpadTouchRecordTests {
    private struct Record {
        var identifier: Int32
        var state: Int32
        var x: Float
        var y: Float
        var majorAxis: Float
        var pressure: Float = 0
    }

    /// Records laid out the way MultitouchSupport sends them, every other byte filled with noise, after `lead` bytes
    /// so a misaligned start is covered too.
    private func bytes(_ records: [Record], lead: Int = 0) -> [UInt8] {
        let stride = TrackpadTouchRecord.stride
        var buffer = [UInt8](repeating: 0xA5, count: lead + records.count * stride)
        buffer.withUnsafeMutableBytes { raw in
            for (index, record) in records.enumerated() {
                let base = lead + index * stride
                raw.storeBytes(of: record.identifier, toByteOffset: base + 16, as: Int32.self)
                raw.storeBytes(of: record.state, toByteOffset: base + 20, as: Int32.self)
                raw.storeBytes(of: record.x, toByteOffset: base + 32, as: Float.self)
                raw.storeBytes(of: record.y, toByteOffset: base + 36, as: Float.self)
                raw.storeBytes(of: record.majorAxis, toByteOffset: base + 60, as: Float.self)
                raw.storeBytes(of: record.pressure, toByteOffset: base + 52, as: Float.self)
            }
        }
        return buffer
    }

    private func decode(_ buffer: [UInt8], lead: Int = 0, count: Int) -> [TrackpadContact] {
        buffer.withUnsafeBytes { raw in
            TrackpadTouchRecord.contacts(in: UnsafeRawBufferPointer(rebasing: raw[lead...]), count: count)
        }
    }

    @Test func layoutIsTheCommunityDocumentedOne() {
        #expect(TrackpadTouchRecord.stride == 96)
        #expect(TrackpadTouchRecord.identifierOffset == 16)
        #expect(TrackpadTouchRecord.stateOffset == 20)
        #expect(TrackpadTouchRecord.xOffset == 32)
        #expect(TrackpadTouchRecord.yOffset == 36)
        #expect(TrackpadTouchRecord.majorAxisOffset == 60)
        #expect(TrackpadTouchRecord.pressureOffset == 52)
    }

    @Test func pressureIsReadAtOffset52() {
        let records = [Record(identifier: 3, state: 4, x: 0.5, y: 0.5, majorAxis: 8, pressure: 487)]
        let contacts = decode(bytes(records, lead: 1), lead: 1, count: 1)
        #expect(contacts.map(\.pressure) == [487])
    }

    @Test func badPressureReadsAsZero() {
        let records = [Record(identifier: 1, state: 4, x: 0.5, y: 0.5, majorAxis: 8, pressure: .nan),
                       Record(identifier: 2, state: 4, x: 0.5, y: 0.5, majorAxis: 8, pressure: .infinity),
                       Record(identifier: 3, state: 4, x: 0.5, y: 0.5, majorAxis: 8, pressure: -5)]
        #expect(decode(bytes(records), count: 3).map(\.pressure) == [0, 0, 0])
    }

    @Test func readsEveryRecordAtItsOffsets() {
        let records = [Record(identifier: 4, state: 4, x: 0.25, y: 0.75, majorAxis: 9.5),
                       Record(identifier: 7, state: 3, x: 0.96, y: 0.5, majorAxis: 20)]
        #expect(decode(bytes(records), count: 2) == [
            TrackpadContact(id: 4, x: 0.25, y: 0.75, size: 9.5),
            TrackpadContact(id: 7, x: 0.96.asFloatDouble, y: 0.5, size: 20),
        ])
    }

    @Test func readsMisalignedRecords() {
        let records = [Record(identifier: 1, state: 4, x: 0.5, y: 0.25, majorAxis: 8)]
        #expect(decode(bytes(records, lead: 3), lead: 3, count: 1) == [TrackpadContact(id: 1, x: 0.5, y: 0.25, size: 8)])
    }

    @Test func dropsRecordsThatAreNotTouching() {
        let records = [Record(identifier: 1, state: 1, x: 0.5, y: 0.5, majorAxis: 8),
                       Record(identifier: 2, state: 4, x: 0.5, y: 0.5, majorAxis: 8),
                       Record(identifier: 3, state: 5, x: 0.5, y: 0.5, majorAxis: 8),
                       Record(identifier: 4, state: 7, x: 0.5, y: 0.5, majorAxis: 8)]
        #expect(decode(bytes(records), count: 4).map(\.id) == [2])
    }

    @Test func dropsPositionsOffThePadAndNotANumber() {
        let records = [Record(identifier: 1, state: 4, x: -0.1, y: 0.5, majorAxis: 8),
                       Record(identifier: 2, state: 4, x: 0.5, y: 1.2, majorAxis: 8),
                       Record(identifier: 3, state: 4, x: .nan, y: 0.5, majorAxis: 8),
                       Record(identifier: 4, state: 4, x: 0.5, y: .infinity, majorAxis: 8),
                       Record(identifier: 5, state: 4, x: 1, y: 0, majorAxis: 8)]
        #expect(decode(bytes(records), count: 5).map(\.id) == [5])
    }

    @Test func aSizeThatIsNotANumberCountsAsAPalm() {
        let records = [Record(identifier: 1, state: 4, x: 0.5, y: 0.5, majorAxis: .nan)]
        let contacts = decode(bytes(records), count: 1)
        #expect(contacts.count == 1)
        #expect(contacts.first.map { $0.size > TrackpadGestureRecognizer.palmSize } == true)
    }

    @Test func neverReadsPastTheBuffer() {
        let records = [Record(identifier: 1, state: 4, x: 0.5, y: 0.5, majorAxis: 8),
                       Record(identifier: 2, state: 4, x: 0.5, y: 0.5, majorAxis: 8)]
        var buffer = bytes(records)
        buffer.removeLast(10)
        #expect(decode(buffer, count: 2).map(\.id) == [1])
        #expect(decode(bytes(records), count: 0).isEmpty)
        #expect(decode(bytes(records), count: -1).isEmpty)
    }

    @Test func readsFromARawPointerAndCount() {
        let records = [Record(identifier: 9, state: 4, x: 0.5, y: 0.5, majorAxis: 8)]
        let buffer = bytes(records)
        let contacts = buffer.withUnsafeBytes { raw in
            TrackpadTouchRecord.contacts(at: raw.baseAddress!, count: 1)
        }
        #expect(contacts.map(\.id) == [9])
    }
}

private extension Double {
    /// The value after a round trip through Float, as the record stores it.
    var asFloatDouble: Double { Double(Float(self)) }
}
