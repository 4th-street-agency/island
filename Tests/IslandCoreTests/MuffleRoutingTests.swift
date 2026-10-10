import CoreAudio
import Foundation
import Testing
@testable import IslandCore

/// Final review I1 and I2: which input buffer is the tap's, and how stereo lands on any output layout.
@Suite struct MuffleRoutingTests {
    /// Writes 3 frames of L = 1, 2, 3 and R = 10, 20, 30 into buffers of the given channel counts; returns each
    /// buffer's samples.
    func route(_ layout: [Int], pair: (Int, Int) = (0, 1)) -> [[Float]] {
        let stereo: [Float] = [1, 10, 2, 20, 3, 30]
        let list = AudioBufferList.allocate(maximumBuffers: layout.count)
        defer { free(list.unsafeMutablePointer) }
        var storage = layout.map { [Float](repeating: -1, count: 3 * $0) }
        for index in layout.indices {
            storage[index].withUnsafeMutableBytes { bytes in
                list[index] = AudioBuffer(mNumberChannels: UInt32(layout[index]), mDataByteSize: UInt32(bytes.count),
                                          mData: bytes.baseAddress)
            }
        }
        stereo.withUnsafeBufferPointer { MuffleRouting.write(stereo: $0.baseAddress!, frames: 3, into: list, stereoPair: pair) }
        return (0..<layout.count).map { index in
            Array(UnsafeBufferPointer(start: list[index].mData!.assumingMemoryBound(to: Float.self), count: 3 * layout[index]))
        }
    }

    @Test func oneInterleavedStereoBuffer() {
        #expect(route([2]) == [[1, 10, 2, 20, 3, 30]])
    }

    @Test func twoMonoBuffersGetLeftThenRight() {
        #expect(route([1, 1]) == [[1, 2, 3], [10, 20, 30]])
    }

    @Test func extraChannelsStaySilent() {
        #expect(route([4]) == [[1, 10, 0, 0, 2, 20, 0, 0, 3, 30, 0, 0]])
        // A stereo pair set to channels 3 and 4.
        #expect(route([4], pair: (2, 3)) == [[0, 0, 1, 10, 0, 0, 2, 20, 0, 0, 3, 30]])
    }

    @Test func aMonoOutputGetsTheMix() {
        #expect(route([1]) == [[5.5, 11, 16.5]])
    }

    @Test func aPairOutsideTheDeviceFallsBackToTheFirstTwo() {
        #expect(route([2], pair: (6, 7)) == [[1, 10, 2, 20, 3, 30]])
    }

    @Test func theTapComesAfterTheOutputDevicesOwnInputs() {
        #expect(MuffleRouting.tapBufferIndex(outputDeviceInputBuffers: 0) == 0)
        #expect(MuffleRouting.tapBufferIndex(outputDeviceInputBuffers: 2) == 2)
    }
}
