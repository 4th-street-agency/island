import AppKit
import AVFoundation
import IslandCore
import os
import ScreenCaptureKit

/// Screen recordings through ScreenCaptureKit (2026-10-26 spec): an `SCStream` with an `SCRecordingOutput` that writes
/// the MP4 itself, with system audio and the microphone from the same stream. Island is left out as an application,
/// so windows it opens mid-recording (the capture menu, Settings) stay out too; the only Island windows recorded are
/// those marked `includedWindowIdentifier` (the face bubble and the live marks).
@MainActor
final class ScreenRecorder: NSObject {
    static let includedWindowIdentifier = NSUserInterfaceItemIdentifier("island.recording.include")

    enum Failure: Error {
        case noDisplay, notRecording, timedOut
    }

    /// The stream ended on its own (a display went away, the menu bar's stop control): the caller keeps the file.
    var onFailure: ((Error) -> Void)?
    /// What ended or spoiled the last recording (the stream's error, or the file's while it was finished); nil after a
    /// clean stop. The caller turns it into the reason a peek gives (stress test item 4).
    private(set) var lastError: Error?
    private(set) var isRecording = false
    private var stream: SCStream?
    private var output: SCRecordingOutput?
    private var display: SCDisplay?
    private var configuration: SCStreamConfiguration?
    private var fileURL: URL?
    /// Set when the stream stops by itself; `stop()` then waits for the file instead of stopping it again.
    private var streamEnded = false
    private var outputFinished = false
    /// One per recording, so a late timeout or callback from an earlier one never resolves this one (final review M1).
    private var session = 0
    private var finishWaiter: CheckedContinuation<Void, Error>?
    private let log = Logger(subsystem: "com.4thstreet.island", category: "record")

    /// `rect` in CoreGraphics global points on `display`, or the whole display when nil.
    func start(display: CaptureDisplay, rect: CGRect?, microphone: Bool, systemAudio: Bool, to url: URL) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let scDisplay = content.displays.first(where: { $0.displayID == display.id }) else { throw Failure.noDisplay }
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
        session += 1
        streamEnded = false
        outputFinished = false
        lastError = nil
        optionChange = nil
        filterChange = nil
        let output = SCRecordingOutput(configuration: recording, delegate: self)
        let stream = SCStream(filter: Self.filter(for: scDisplay, in: content), configuration: config, delegate: self)
        try stream.addRecordingOutput(output)
        try await stream.startCapture()
        self.stream = stream
        self.output = output
        self.display = scDisplay
        configuration = config
        fileURL = url
        isRecording = true
        log.info("""
            record.started size=\(size.width, privacy: .public)x\(size.height, privacy: .public) \
            mic=\(microphone, privacy: .public) audio=\(systemAudio, privacy: .public)
            """)
    }

    /// Turns the microphone off or on in a running recording (the controls card's Mic button). False if the stream
    /// would not take the change.
    func setMicrophone(_ on: Bool) async -> Bool {
        await setOption(\.captureMicrophone, to: on, name: "microphone").value
    }

    /// Shows or hides the pointer in a running recording (live markup hides its crosshair, Isaac 2026-12-21). Queued
    /// before it returns, so a hide and a show right after it land in that order. False if the stream would not take it.
    @discardableResult
    func setShowsCursor(_ shown: Bool) -> Task<Bool, Never> {
        setOption(\.showsCursor, to: shown, name: "cursor")
    }

    /// The change being sent to the stream; the next one waits for it. A click on Mic while drawing changes the
    /// microphone and the pointer at once, on the one configuration (2026-12-22).
    private var optionChange: Task<Bool, Never>?

    private func setOption(_ option: ReferenceWritableKeyPath<SCStreamConfiguration, Bool>, to value: Bool,
                           name: String) -> Task<Bool, Never> {
        let previous = optionChange
        let current = session
        let change = Task { @MainActor () -> Bool in
            _ = await previous?.value
            guard isRecording, current == session, let stream, let configuration else { return false }
            let before = configuration[keyPath: option]
            configuration[keyPath: option] = value
            do {
                try await stream.updateConfiguration(configuration)
                log.info("record.\(name, privacy: .public) \(value, privacy: .public)")
                return true
            } catch {
                configuration[keyPath: option] = before
                log.error("record.\(name, privacy: .public)Failed \(String(describing: error), privacy: .public)")
                return false
            }
        }
        optionChange = change
        return change
    }

    /// The filter refresh under way; the next one waits for it and then reads the windows afresh, so an older read never
    /// replaces a newer one and drops the marks again (2026-12-22).
    private var filterChange: Task<Void, Never>?

    /// Re-reads the windows so a bubble or the live marks that appeared after the start are in the recording.
    func refreshFilter() {
        guard isRecording else { return }
        let previous = filterChange
        let current = session
        filterChange = Task { @MainActor in
            await previous?.value
            guard isRecording, current == session else { return }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard isRecording, current == session, let stream, let display else { return }
                try await stream.updateContentFilter(Self.filter(for: display, in: content))
                log.info("record.filterUpdated")
            } catch {
                log.error("record.filterFailed \(String(describing: error), privacy: .public)")
            }
        }
    }

    /// Stops and waits for the file to be finished (at most 10 s, or 3 s when the stream already ended), then returns it
    /// if there is one. Whether it plays is the caller's to check (stress test item 4: a file that merely exists was
    /// kept), with `lastError` saying what went wrong.
    func stop() async throws -> URL {
        guard let fileURL else { throw Failure.notRecording }
        let current = session
        isRecording = false
        if !outputFinished {
            do {
                try await withCheckedThrowingContinuation { (waiter: CheckedContinuation<Void, Error>) in
                    finishWaiter = waiter
                    if !streamEnded, let stream {
                        Task { @MainActor in
                            do { try await stream.stopCapture() } catch { self.resumeFinish(with: error, session: current) }
                        }
                    }
                    let wait: TimeInterval = streamEnded ? 3 : 10
                    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                        MainActor.assumeIsolated { self?.resumeFinish(with: Failure.timedOut, session: current) }
                    }
                }
            } catch {
                if lastError == nil { lastError = error }
                // A stream that ended by itself may already have written a playable file: the caller checks it.
                guard FileManager.default.fileExists(atPath: fileURL.path) else { throw error }
                log.error("record.stopWithoutFinish \(String(describing: error), privacy: .public); keeping the file")
            }
        }
        stream = nil
        output = nil
        display = nil
        configuration = nil
        self.fileURL = nil
        log.info("record.finished \(fileURL.lastPathComponent, privacy: .public)")
        return fileURL
    }

    private func resumeFinish(with error: Error?, session: Int) {
        guard session == self.session, let waiter = finishWaiter else { return }
        finishWaiter = nil
        if let error { waiter.resume(throwing: error) } else { waiter.resume() }
    }

    /// Everything on the display but Island's chrome: its normal windows and the ones marked to be recorded show.
    private static func filter(for display: SCDisplay, in content: SCShareableContent) -> SCContentFilter {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let included = Set(NSApp.windows.filter { $0.identifier == includedWindowIdentifier && $0.isVisible }
            .map { CGWindowID($0.windowNumber) })
        // Island's normal windows (Settings) are recorded as any app's are; only its chrome is left out.
        let shown = { (window: SCWindow) in
            included.contains(window.windowID) || !CaptureGeometry.hidesOwnWindow(layer: window.windowLayer)
        }
        let excepted = content.windows.filter { $0.owningApplication?.processID == ownPID && shown($0) }
        guard let island = content.applications.first(where: { $0.processID == ownPID }) else {
            let excluded = content.windows.filter { $0.owningApplication?.processID == ownPID && !shown($0) }
            return SCContentFilter(display: display, excludingWindows: excluded)
        }
        return SCContentFilter(display: display, excludingApplications: [island], exceptingWindows: excepted)
    }
}

extension ScreenRecorder: SCRecordingOutputDelegate, SCStreamDelegate {
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        let id = ObjectIdentifier(recordingOutput)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard id == self.output.map(ObjectIdentifier.init) else { return }
                self.outputFinished = true
                self.resumeFinish(with: nil, session: self.session)
            }
        }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        let id = ObjectIdentifier(recordingOutput)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard id == self.output.map(ObjectIdentifier.init) else { return }
                self.log.error("record.outputFailed \(error.localizedDescription, privacy: .public)")
                if self.finishWaiter != nil { self.resumeFinish(with: error, session: self.session) } else { self.ended(error) }
            }
        }
    }

    nonisolated func stream(_ stream: SCStream, didStopWithError error: Error) {
        let id = ObjectIdentifier(stream)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                guard id == self.stream.map(ObjectIdentifier.init) else { return }
                self.log.error("record.streamStopped \(error.localizedDescription, privacy: .public)")
                self.streamEnded = true
                if self.finishWaiter == nil { self.ended(error) }
            }
        }
    }

    /// The recording ended without a stop: let the owner finish it (which keeps the file).
    private func ended(_ error: Error) {
        guard isRecording else { return }
        lastError = error
        onFailure?(error)
    }

    /// Whether macOS itself ended the stream: its menu bar stop control, or the system.
    static func stoppedBySystem(_ error: Error) -> Bool {
        guard let code = (error as? SCStreamError)?.code else { return false }
        return code == .userStopped || code == .systemStoppedStream
    }

    /// The error and the errors under it, as domain and code, for `RecordingStopReason`.
    static func chain(_ error: Error) -> [RecordingError] {
        var chain: [RecordingError] = []
        var current: NSError? = error as NSError
        while let next = current, chain.count < 8 {
            chain.append(RecordingError(domain: next.domain, code: next.code))
            current = next.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return chain
    }
}
