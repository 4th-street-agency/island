// Reads a recording with AVFoundation, for machines without ffmpeg (the Mac mini, 2026-12-28). Prints the length, the
// video's edits and whether a picture decodes every half second, and for each sound track its channels and its
// loudness second by second (dBFS; below -50 is silence). Usage: swiftc -O clip-info.swift -o clip-info && clip-info FILE
import AVFoundation
setvbuf(stdout, nil, _IONBF, 0)
guard CommandLine.arguments.count > 1 else { print("usage: clip-info FILE"); exit(1) }
let url = URL(fileURLWithPath: CommandLine.arguments[1])
let asset = AVURLAsset(url: url)
func f(_ t: CMTime) -> String { String(format: "%.2f", t.seconds) }
let done = DispatchSemaphore(value: 0)
Task {
    do {
        let (playable, duration) = try await asset.load(.isPlayable, .duration)
        print("file: \(url.lastPathComponent)  plays: \(playable)  length: \(f(duration)) s")
        for track in try await asset.loadTracks(withMediaType: .video) {
            let range = try await track.load(.timeRange)
            let segments = try await track.load(.segments)
            let empty = segments.filter(\.isEmpty).map { "\(f($0.timeMapping.target.start))+\(f($0.timeMapping.target.duration))" }
            print("video: \(f(range.start))+\(f(range.duration)) s, \(segments.count) edits, empty: \(empty.isEmpty ? "none" : empty.joined(separator: " "))")
        }
        let generator = AVAssetImageGenerator(asset: asset)
        var missing: [String] = []
        var time = 0.25
        while time < duration.seconds {
            if (try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600))) == nil { missing.append(String(format: "%.2f", time)) }
            time += 0.5
        }
        print("pictures: \(missing.isEmpty ? "every half second decodes" : "none at " + missing.joined(separator: " "))")
        for (index, track) in try await asset.loadTracks(withMediaType: .audio).enumerated() {
            let range = try await track.load(.timeRange)
            let formats = try await track.load(.formatDescriptions)
            let channels = formats.first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee.mChannelsPerFrame } ?? 0
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMIsFloatKey: true, AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsNonInterleaved: false, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
            ])
            reader.add(output)
            reader.startReading()
            var perSecond: [Int: (sum: Double, count: Int)] = [:]
            while let buffer = output.copyNextSampleBuffer() {
                let start = CMSampleBufferGetPresentationTimeStamp(buffer).seconds
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
                var length = 0
                var pointer: UnsafeMutablePointer<Int8>?
                CMBlockBufferGetDataPointer(block, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: &length, dataPointerOut: &pointer)
                guard let pointer else { continue }
                pointer.withMemoryRebound(to: Float.self, capacity: length / 4) { samples in
                    for i in 0..<(length / 4) {
                        let second = Int(start + Double(i) / 48_000)
                        let value = Double(samples[i])
                        perSecond[second, default: (0, 0)].sum += value * value
                        perSecond[second, default: (0, 0)].count += 1
                    }
                }
            }
            let line = perSecond.keys.sorted().map { second -> String in
                let entry = perSecond[second]!
                let rms = (entry.sum / Double(max(1, entry.count))).squareRoot()
                return "\(second)s:\(rms > 0 ? Int((20 * log10(rms)).rounded()) : -120)"
            }
            print("sound \(index): \(channels) ch, \(f(range.start))+\(f(range.duration)) s, dBFS per second: \(line.joined(separator: " "))")
        }
    } catch {
        print("error: \(error)")
    }
    done.signal()
}
done.wait()
