import CoreAudio
import Foundation

/// Where the muffle's audio comes from and goes to in its aggregate device (final review I1 and I2, 2026-10-09).
public enum MuffleRouting {
    /// The tap's buffer in the aggregate's input list: it follows the output device's own input buffers (a display
    /// or interface with microphones has some).
    public static func tapBufferIndex(outputDeviceInputBuffers: Int) -> Int {
        max(0, outputDeviceInputBuffers)
    }

    /// Writes interleaved stereo into every output buffer. Channels are counted across buffers (0-based, so a
    /// non-interleaved stereo device's two buffers are channels 0 and 1); left and right go to `stereoPair`, every
    /// other channel is silent, and a one-channel device gets the mix. A pair outside the device uses 0 and 1.
    public static func write(stereo: UnsafePointer<Float>, frames: Int, into list: UnsafeMutableAudioBufferListPointer,
                             stereoPair: (Int, Int)) {
        var total = 0
        for buffer in list { total += Int(buffer.mNumberChannels) }
        let pair = stereoPair.0 < total && stereoPair.1 < total ? stereoPair : (0, 1)
        var first = 0
        for buffer in list {
            let channels = Int(buffer.mNumberChannels)
            guard channels > 0, let data = buffer.mData?.assumingMemoryBound(to: Float.self) else {
                first += channels
                continue
            }
            let count = min(frames, Int(buffer.mDataByteSize) / MemoryLayout<Float>.size / channels)
            for frame in 0..<count {
                let left = stereo[frame * 2], right = stereo[frame * 2 + 1]
                for channel in 0..<channels {
                    let device = first + channel
                    let value: Float
                    if total == 1 {
                        value = (left + right) / 2
                    } else if device == pair.0 {
                        value = left
                    } else if device == pair.1 {
                        value = right
                    } else {
                        value = 0
                    }
                    data[frame * channels + channel] = value
                }
            }
            first += channels
        }
    }
}
