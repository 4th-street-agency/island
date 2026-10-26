import AppKit
import AVFoundation
import IslandCore
import os
import ScreenCaptureKit

/// Screen recordings through ScreenCaptureKit (2026-10-26 spec): an `SCStream` with an `SCRecordingOutput` that writes
/// the MP4 itself, with system audio and the microphone from the same stream. Every Island window is left out except
/// those marked `includedWindowIdentifier` (the face bubble).
@MainActor
final class ScreenRecorder: NSObject {
    static let includedWindowIdentifier = NSUserInterfaceItemIdentifier("island.recording.include")

    enum Failure: Error {
        case noDisplay, notRecording, timedOut
    }

    /// The stream or the file failed on its own (a display went away, the disk filled): the caller keeps the file.
    var onFailure: ((Error) -> Void)?
    private(set) var isRecording = false
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var fileURL: URL?
    private var finishWaiter: CheckedContinuation<Void, Error>?
    private let log = Logger(subsystem: "com.4thstreet.island", category: "record")

    /// `rect` in CoreGraphics global points on `display`, or the whole display when nil.
    func start(display: CaptureDisplay, rect: CGRect?, microphone: Bool, systemAudio: Bool, to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw Failure.noDisplay }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let included = Set(NSApp.windows.filter { $0.identifier == Self.includedWindowIdentifier }
            .map { CGWindowID($0.windowNumber) })
        let excluded = content.windows.filter {
            $0.owningApplication?.processID == ownPID && !included.contains($0.windowID)
        }
        let filter = SCContentFilter(display: scDisplay, excludingWindows: excluded)
        let area = rect.map { CaptureGeometry.localRect($0, on: display) } ?? CGRect(origin: .zero, size: display.frame.size)
        let size = RecordingSize.pixels(forPoints: area.size)
        let config = SCStreamConfiguration()
        config.sourceRect = area
        config.width = size.width
        config.height = size.height
        config.minimumFrameInterval = CMTime(value: 1, timescale: 30)
        config.showsCursor = true
        config.queueDepth = 6
        config.capturesAudio = systemAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = microphone
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = url
        recording.outputFileType = .mp4
        recording.videoCodecType = .h264
        let output = SCRecordingOutput(configuration: recording, delegate: self)
        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        self.stream = stream
        self.output = output
        fileURL = url
        isRecording = true
        log.info("""
            record.started size=\(size.width, privacy: .public)x\(size.height, privacy: .public) \
            mic=\(microphone, privacy: .public) audio=\(systemAudio, privacy: .public) \
            excluded=\(excluded.count, privacy: .public) included=\(included.count, privacy: .public)
            """)
    }

    /// Stops and waits for the file to be finished (at most 10 s), then returns it.
    func stop() async throws -> URL {
        guard let stream, let fileURL else { throw Failure.notRecording }
        isRecording = false
        try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
            finishWaiter = waiter
            Task { @MainActor in
                do { try await stream.stopCapture() } catch { self.resumeFinish(with: error) }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                MainActor.assumeIsolated { self?.resumeFinish(with: Failure.timedOut) }
            }
        }
        self.stream = nil
        output = nil
        self.fileURL = nil
        log.info("record.finished \(fileURL.lastPathComponent, privacy: .public)")
        return fileURL
    }

    private func resumeFinish(with error: Error?) {
        guard let waiter = finishWaiter else { return }
        finishWaiter = nil
        if let error { waiter.resume(throwing: error) } else { waiter.resume() }
    }
}

extension ScreenRecorder: SCRecordingOutputDelegate, SCStreamDelegate {
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.resumeFinish(with: nil) } }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.log.error("record.outputFailed \(error.localizedDescription, privacy: .public)")
                if self.finishWaiter != nil { self.resumeFinish(with: error) } else { self.failed(error) }
            }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.log.error("record.streamStopped \(error.localizedDescription, privacy: .public)")
                if self.finishWaiter == nil { self.failed(error) }
            }
        }
    }

    private func failed(_ error: Error) {
        guard isRecording else { return }
        isRecording = false
        onFailure?(error)
    }
}
