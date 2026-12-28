import AVFoundation
import Foundation
import Testing
@testable import IslandCore

/// The Mic button fix's join on real files (2026-12-28): parts written as ScreenCaptureKit writes them (H.264 video,
/// AAC sound), joined without re-encoding.
@Suite(.serialized) struct RecordingJoinerTests {
    /// Writes `seconds` of 64 by 64 H.264 video at 30 fps, with one AAC track per entry of `sound` (its channel count).
    /// `pictures`: seconds of video, when shorter than the sound (a still screen writes no frames).
    /// `pictures`: seconds of video, when shorter than the sound (a still screen writes no frames); `picturesFrom`: when
    /// the first frame comes, for a screen still at the start.
    static func writePart(_ url: URL, seconds: Double, sound: [Int], pictures: Double? = nil,
                          picturesFrom: Double = 0) async throws {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 64, AVVideoHeightKey: 64,
        ])
        video.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: 64, kCVPixelBufferHeightKey as String: 64,
        ])
        writer.add(video)
        let audio = sound.map { channels in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: channels,
            ])
            input.expectsMediaDataInRealTime = false
            writer.add(input)
            return (input, channels)
        }
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        // Each input is fed when the writer asks, as Apple's pattern does: feeding them in turn can stall the writer.
        let frames = Int((pictures ?? seconds) * 30)
        let samples = Int(seconds * 48_000), chunk = 1024
        let group = DispatchGroup()
        group.enter()
        var frame = 0
        video.requestMediaDataWhenReady(on: DispatchQueue(label: "test.video")) {
            while video.isReadyForMoreMediaData {
                guard frame < frames else { video.markAsFinished(); group.leave(); return }
                var buffer: CVPixelBuffer?
                CVPixelBufferCreate(nil, 64, 64, kCVPixelFormatType_32BGRA, nil, &buffer)
                guard let pixels = buffer else { return }
                CVPixelBufferLockBaseAddress(pixels, [])
                memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame * 7 % 255), CVPixelBufferGetDataSize(pixels))
                CVPixelBufferUnlockBaseAddress(pixels, [])
                _ = adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame + Int(picturesFrom * 30)), timescale: 30))
                frame += 1
            }
        }
        for (index, (input, channels)) in audio.enumerated() {
            group.enter()
            var written = 0
            input.requestMediaDataWhenReady(on: DispatchQueue(label: "test.audio.\(index)")) {
                while input.isReadyForMoreMediaData {
                    guard written < samples else { input.markAsFinished(); group.leave(); return }
                    let count = min(chunk, samples - written)
                    guard let sound = try? Self.tone(start: written, frames: count, channels: channels) else { return }
                    _ = input.append(sound)
                    written += count
                }
            }
        }
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            group.notify(queue: .global()) { done.resume() }
        }
        await writer.finishWriting()
        #expect(writer.status == .completed, "\(String(describing: writer.error))")
    }

    /// Interleaved float PCM at 48 kHz, a quiet tone.
    static func tone(start: Int, frames: Int, channels: Int) throws -> CMSampleBuffer {
        var format = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: UInt32(4 * channels),
            mFramesPerPacket: 1, mBytesPerFrame: UInt32(4 * channels), mChannelsPerFrame: UInt32(channels),
            mBitsPerChannel: 32, mReserved: 0)
        var description: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &format, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &description)
        let bytes = frames * channels * 4
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil,
                                           customBlockSource: nil, offsetToData: 0, dataLength: bytes, flags: 0,
                                           blockBufferOut: &block)
        let data = try #require(block)
        let samples = (0..<frames * channels).map { index in Float(sin(Double(start + index / channels) * 0.05) * 0.1) }
        _ = samples.withUnsafeBytes { CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: data,
                                                                     offsetIntoDestination: 0, dataLength: bytes) }
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: data, formatDescription: try #require(description), sampleCount: frames,
            presentationTimeStamp: CMTime(value: CMTimeValue(start), timescale: 48_000), packetDescriptions: nil,
            sampleBufferOut: &buffer)
        return try #require(buffer)
    }

    static func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("RecordingJoinerTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func describe(_ url: URL) async throws -> (seconds: Double, video: Int, audio: [Int]) {
        let asset = AVURLAsset(url: url)
        let (playable, duration) = try await asset.load(.isPlayable, .duration)
        #expect(playable)
        let video = try await asset.loadTracks(withMediaType: .video)
        var audio: [Int] = []
        for track in try await asset.loadTracks(withMediaType: .audio) {
            let formats = try await track.load(.formatDescriptions)
            audio.append(Int(CMAudioFormatDescriptionGetStreamBasicDescription(formats[0])!.pointee.mChannelsPerFrame))
        }
        return (duration.seconds, video.count, audio)
    }

    @Test func partsWithTheMicrophoneOnInTheMiddleBecomeOneVideo() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = RecordingTake(name: "Island Recording test.mp4")
        let names = [take.name, RecordingTake.partName(take.name, index: 1), RecordingTake.partName(take.name, index: 2)]
        let parts = names.map { folder.appendingPathComponent($0) }
        // System sound throughout (stereo); the microphone (mono) only in the middle part.
        try await Self.writePart(parts[0], seconds: 1, sound: [2])
        try await Self.writePart(parts[1], seconds: 2, sound: [2, 1])
        try await Self.writePart(parts[2], seconds: 1, sound: [2])
        var lines: [String] = []
        let result = await RecordingJoiner.join(parts, into: parts[0], through: folder.appendingPathComponent(take.joinedName),
                                                log: { lines.append($0) })
        #expect(result.files == [parts[0]], "\(lines)")
        #expect(result.lost.isEmpty)
        let joined = try await Self.describe(parts[0])
        #expect(abs(joined.seconds - 4) < 0.1)
        #expect(joined.video == 1)
        #expect(joined.audio.sorted() == [1, 2])
        // The other parts are gone, and so is the temporary join.
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(left == [take.name])
    }

    @Test func talkOverAStillScreenIsKeptWithThePictureHeld() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = (0..<2).map { folder.appendingPathComponent("Island Recording h part \($0 + 1).mp4") }
        try await Self.writePart(parts[0], seconds: 2, sound: [1], pictures: 1)
        try await Self.writePart(parts[1], seconds: 2, sound: [1], pictures: 1)
        let destination = folder.appendingPathComponent("Island Recording h.mp4")
        var lines: [String] = []
        let result = await RecordingJoiner.join(parts, into: destination, through: folder.appendingPathComponent("Joining h.mp4"),
                                                log: { lines.append($0) })
        #expect(result.files == [destination], "\(lines)")
        let joined = try await Self.describe(destination)
        #expect(abs(joined.seconds - 4) < 0.1)
        let asset = AVURLAsset(url: destination)
        let picture = try #require(try await asset.loadTracks(withMediaType: .video).first)
        #expect(abs(try await picture.load(.timeRange).duration.seconds - 4) < 0.15)
        let sound = try #require(try await asset.loadTracks(withMediaType: .audio).first)
        #expect(abs(try await sound.load(.timeRange).duration.seconds - 4) < 0.1)
    }

    /// The screen was still when the microphone came on: the part's first frame comes late. The picture before it is
    /// held, never a stretch with no picture (third audit, 2026-12-28).
    @Test func aStillScreenAfterAPressShowsTheLastPicture() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = (0..<2).map { folder.appendingPathComponent("Island Recording l part \($0 + 1).mp4") }
        try await Self.writePart(parts[0], seconds: 2, sound: [])
        try await Self.writePart(parts[1], seconds: 2, sound: [1], pictures: 1, picturesFrom: 1)
        let destination = folder.appendingPathComponent("Island Recording l.mp4")
        var lines: [String] = []
        let result = await RecordingJoiner.join(parts, into: destination, through: folder.appendingPathComponent("Joining l.mp4"),
                                                log: { lines.append($0) })
        #expect(result.files == [destination], "\(lines)")
        let asset = AVURLAsset(url: destination)
        #expect(abs(try await Self.describe(destination).seconds - 4) < 0.1)
        let picture = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let gaps = try await picture.load(.segments).filter(\.isEmpty)
        #expect(gaps.isEmpty, "\(gaps.map { $0.timeMapping.target })")
        let generator = AVAssetImageGenerator(asset: asset)
        for second in [0.5, 1.5, 2.2, 2.8, 3.5] {
            _ = try await generator.image(at: CMTime(seconds: second, preferredTimescale: 600))
        }
    }

    @Test func aPartWithoutSoundLeavesSilence() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = (0..<2).map { folder.appendingPathComponent("Island Recording s part \($0 + 1).mp4") }
        try await Self.writePart(parts[0], seconds: 1.5, sound: [])
        try await Self.writePart(parts[1], seconds: 1, sound: [1])
        let destination = folder.appendingPathComponent("Island Recording s.mp4")
        let result = await RecordingJoiner.join(parts, into: destination, through: folder.appendingPathComponent("Joining s.mp4"))
        #expect(result.files == [destination])
        let joined = try await Self.describe(destination)
        #expect(abs(joined.seconds - 2.5) < 0.1)
        #expect(joined.audio == [1])
    }

    @Test func aPartThatDoesNotPlayIsLeftOutAndNamed() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = (0..<3).map { folder.appendingPathComponent("Island Recording b part \($0 + 1).mp4") }
        try await Self.writePart(parts[0], seconds: 1, sound: [2])
        try Data("not a video".utf8).write(to: parts[1])
        try await Self.writePart(parts[2], seconds: 1, sound: [2])
        let result = await RecordingJoiner.join(parts, into: parts[0], through: folder.appendingPathComponent("Joining b.mp4"))
        #expect(result.files == [parts[0]])
        #expect(result.lost == [parts[1]])
        // The part that did not play stays for the launch sweep; the one joined in is gone.
        #expect(FileManager.default.fileExists(atPath: parts[1].path))
        #expect(!FileManager.default.fileExists(atPath: parts[2].path))
        #expect(abs(try await Self.describe(parts[0]).seconds - 2) < 0.1)
    }

    @Test func aFirstPartThatDoesNotPlayMovesAsideAndIsKept() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let take = RecordingTake(name: "Island Recording f.mp4")
        let parts = (0..<3).map { folder.appendingPathComponent(RecordingTake.partName(take.name, index: $0)) }
        try Data("not a video".utf8).write(to: parts[0])
        try await Self.writePart(parts[1], seconds: 1, sound: [])
        try await Self.writePart(parts[2], seconds: 1, sound: [])
        let result = await RecordingJoiner.join(parts, into: parts[0], through: folder.appendingPathComponent(take.joinedName))
        let aside = folder.appendingPathComponent("Island Recording f part 1.mp4")
        #expect(result.files == [parts[0]])
        #expect(result.lost == [aside])
        #expect(try Data(contentsOf: aside) == Data("not a video".utf8))
        #expect(abs(try await Self.describe(parts[0]).seconds - 2) < 0.1)
    }

    @Test func oneThatPlaysIsReturnedAsItIs() async throws {
        let folder = try Self.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let parts = (0..<2).map { folder.appendingPathComponent("Island Recording o part \($0 + 1).mp4") }
        try Data().write(to: parts[0])
        try await Self.writePart(parts[1], seconds: 1, sound: [])
        let result = await RecordingJoiner.join(parts, into: parts[0], through: folder.appendingPathComponent("Joining o.mp4"))
        #expect(result.files == [parts[1]])
        #expect(result.lost == [parts[0]])
    }
}
