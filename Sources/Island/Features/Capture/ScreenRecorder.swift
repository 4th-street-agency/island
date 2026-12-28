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
    /// The output writing the current part; nil for a moment during a Mic switch.
    private var output: SCRecordingOutput?
    private var display: SCDisplay?
    /// A change through `updateConfiguration` ends the recording's file, with no error: "In case client update the
    /// stream configuration during recording, recording will be stopped as well" (SCStream.h; measured 2026-12-28).
    private var configuration: SCStreamConfiguration?
    /// The recording's own name: its first part, and the joined file.
    private var fileURL: URL?
    /// Set when the stream stops by itself; `stop()` then waits for the files instead of stopping it again.
    private var streamEnded = false
    /// The recording's files: a Mic press closes one and opens the next (2026-12-28).
    private var take: RecordingTake?
    /// Which part of `take` each output writes. Every output is held in `outputs` until the stop, so no identifier is
    /// reused by a later output while a callback for it is on its way (audit, 2026-12-28).
    private var partOfOutput: [ObjectIdentifier: Int] = [:]
    private var outputs: [SCRecordingOutput] = []
    /// A part ended by itself and the recording is about to end: no Mic switch starts meanwhile.
    private var endingEarly = false
    /// Parts that did not play and were left out of the last recording, for the caller's peek.
    private(set) var lostParts = 0
    /// The Mic change under way; the next one, and a stop, wait for it.
    private var micChange: Task<Bool, Never>?
    /// One per recording, so a late timeout or callback from an earlier one never resolves this one (final review M1).
    private var session = 0
    private var finishWaiter: CheckedContinuation<Void, Error>?
    private let log = Logger(subsystem: "com.4thstreet.island", category: "record")

    /// Every file of the recording under way, the parts and the join, which the launch sweep must leave alone.
    var files: [URL] {
        guard let fileURL, let take else { return [] }
        let folder = fileURL.deletingLastPathComponent()
        return (take.parts + [take.joinedName]).map { folder.appendingPathComponent($0) }
    }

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
        session += 1
        streamEnded = false
        lastError = nil
        filterChange = nil
        micChange = nil
        endingEarly = false
        lostParts = 0
        let output = Self.output(to: url, delegate: self)
        take = RecordingTake(name: url.lastPathComponent)
        partOfOutput = [ObjectIdentifier(output): 0]
        outputs = [output]
        let stream = SCStream(filter: Self.filter(for: scDisplay, in: content), configuration: config, delegate: self)
        do {
            try stream.addRecordingOutput(output)
            try await stream.startCapture()
        } catch {
            take = nil
            partOfOutput = [:]
            outputs = []
            throw error
        }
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

    private static func output(to url: URL, delegate: SCRecordingOutputDelegate) -> SCRecordingOutput {
        let recording = SCRecordingOutputConfiguration()
        recording.outputURL = url
        recording.outputFileType = .mp4
        recording.videoCodecType = .h264
        return SCRecordingOutput(configuration: recording, delegate: delegate)
    }

    /// Turns the microphone off or on in a running recording (the controls card's Mic button). A configuration change
    /// ends the file being written (see `configuration`), so the current part is closed first and the next part opens on
    /// the same stream after the change; `stop()` joins them (Isaac 2026-12-28: "yes, fix the Mic button next"). One
    /// change at a time. False if the microphone did not change; the recording goes on either way.
    func setMicrophone(_ on: Bool) async -> Bool {
        let previous = micChange
        let asked = session
        let change = Task { @MainActor () -> Bool in
            _ = await previous?.value
            // Asked during an earlier recording: never applied to a later one.
            guard asked == session else { return false }
            return await switchMicrophone(on)
        }
        micChange = change
        return await change.value
    }

    private func switchMicrophone(_ on: Bool) async -> Bool {
        let current = session
        guard isRecording, !streamEnded, !endingEarly, let stream, let configuration, let old = output, let fileURL
        else { return false }
        guard configuration.captureMicrophone != on else { return true }
        guard let next = take?.beginSwitch() else { return false }
        let began = Date()
        do {
            try stream.removeRecordingOutput(old)
        } catch {
            take?.switchFailed()
            log.error("record.partCloseFailed \(String(describing: error), privacy: .public)")
            return false
        }
        output = nil
        configuration.captureMicrophone = on
        var changed = true
        do {
            try await stream.updateConfiguration(configuration)
        } catch {
            configuration.captureMicrophone = !on
            changed = false
            log.error("record.microphoneFailed \(String(describing: error), privacy: .public)")
        }
        guard isRecording, current == session, !streamEnded, !endingEarly, let take else {
            // A stop, or the stream's end, overtook the switch: the recording ends with the parts written so far. Only
            // this recording's take: a later one may be switching itself.
            if current == session {
                self.take?.switchFailed()
                settleFinish()
            }
            return false
        }
        let part = take.parts.count - 1
        let newOutput = Self.output(to: fileURL.deletingLastPathComponent().appendingPathComponent(next), delegate: self)
        outputs.append(newOutput)
        partOfOutput[ObjectIdentifier(newOutput)] = part
        do {
            try stream.addRecordingOutput(newOutput)
        } catch {
            self.take?.switchFailed()
            // The recording is ending: the old part's finish, still on its way, is expected.
            self.take?.beginStop()
            log.error("record.partOpenFailed \(String(describing: error), privacy: .public)")
            // Nothing is written any more: end the recording with what it has, and say so.
            ended(error)
            return false
        }
        output = newOutput
        self.take?.switchFinished()
        let gap = Int(Date().timeIntervalSince(began) * 1000)
        log.info("record.microphone \(configuration.captureMicrophone, privacy: .public) part=\(part + 1, privacy: .public) switchMs=\(gap, privacy: .public)")
        return changed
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

    /// Stops and waits for every part to be finished (at most 10 s, or 3 s when the stream already ended), then returns
    /// the recording: one file, the parts joined (`join`), or the parts side by side when they could not be joined.
    /// Whether it plays is the caller's to check (stress test item 4: a file that merely exists was kept), with
    /// `lastError` saying what went wrong.
    func stop(join: Bool = true) async throws -> [URL] {
        guard let fileURL else { throw Failure.notRecording }
        let current = session
        isRecording = false
        // Before waiting for a switch, so a part it closed is never taken for one that ended by itself.
        take?.beginStop()
        if let micChange { await Self.wait(for: micChange, atMost: 5) }
        // A switch still stuck after that opens no part: the stop must not wait for one (second audit, 2026-12-28).
        take?.switchFailed()
        if take?.allFinished == false {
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
                // A stream that ended by itself may already have written playable files: the caller checks them.
                log.error("record.stopWithoutFinish \(String(describing: error), privacy: .public); keeping the files")
            }
        } else if !streamEnded, let stream {
            // Every part is closed already (a part could not be opened): only the stream is left to stop.
            try? await stream.stopCapture()
        }
        let folder = fileURL.deletingLastPathComponent()
        let names = take?.parts ?? [fileURL.lastPathComponent]
        let joinedName = take?.joinedName ?? fileURL.lastPathComponent
        let parts = names.map { folder.appendingPathComponent($0) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
        var result = parts
        if join, parts.count > 1 {
            let log = self.log
            let joined = await RecordingJoiner.join(parts, into: fileURL, through: folder.appendingPathComponent(joinedName),
                                                    log: { log.info("\($0, privacy: .public)") })
            result = joined.files
            lostParts = joined.lost.count
        }
        stream = nil
        output = nil
        display = nil
        configuration = nil
        take = nil
        partOfOutput = [:]
        outputs = []
        self.fileURL = nil
        guard !result.isEmpty else { throw lastError ?? Failure.notRecording }
        log.info("record.finished \(fileURL.lastPathComponent, privacy: .public) parts=\(names.count, privacy: .public) files=\(result.count, privacy: .public)")
        return result
    }

    /// Waits for `task`, but no longer than `seconds`: a configuration change on a dying stream may never return, and a
    /// stop (or a quit) must not hang on it.
    private static func wait(for task: Task<Bool, Never>, atMost seconds: TimeInterval) async {
        final class Once { var done = false }
        let once = Once()
        await withCheckedContinuation { (waiter: CheckedContinuation<Void, Never>) in
            let finish = { @MainActor in
                guard !once.done else { return }
                once.done = true
                waiter.resume()
            }
            Task { @MainActor in
                _ = await task.value
                finish()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { finish() } }
        }
    }

    private func resumeFinish(with error: Error?, session: Int) {
        guard session == self.session, let waiter = finishWaiter else { return }
        finishWaiter = nil
        if let error { waiter.resume(throwing: error) } else { waiter.resume() }
    }

    /// A part finished writing, or failed (`error`). The one being written finishing by itself would lose the rest of
    /// the recording without a word (HANDOFF 2026-12-28): end the recording, keep what was written and say so.
    private func partFinished(_ output: SCRecordingOutput, error: Error?) {
        guard outputs.contains(where: { $0 === output }), let part = partOfOutput[ObjectIdentifier(output)], take != nil,
              let meaning = take?.finished(part: part) else { return }
        if let error {
            log.error("record.outputFailed part=\(part + 1, privacy: .public) \(error.localizedDescription, privacy: .public)")
            if finishWaiter != nil {
                if lastError == nil { lastError = error }
            } else if meaning == .endedEarly {
                ended(error)
            }
        } else if meaning == .endedEarly {
            endedEarly()
        }
        settleFinish()
    }

    /// A stop waiting for the parts goes on once none is left to finish.
    private func settleFinish() {
        if finishWaiter != nil, take?.allFinished == true { resumeFinish(with: nil, session: session) }
    }

    /// Waits a moment first: when a display goes away or macOS stops the stream, the stream's own error may come just
    /// after the file's end, and it names the reason better.
    private func endedEarly() {
        log.error("record.endedEarly")
        endingEarly = true
        let current = session
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, current == self.session, self.lastError == nil else { return }
                let early = RecordingError.endedEarly
                self.ended(NSError(domain: early.domain, code: early.code))
            }
        }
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
    // The output itself travels to the main queue, so it is alive when it is looked up and its identifier cannot
    // belong to a newer output (second audit, 2026-12-28).
    nonisolated func recordingOutputDidFinishRecording(_ recordingOutput: SCRecordingOutput) {
        nonisolated(unsafe) let output = recordingOutput
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.partFinished(output, error: nil) }
        }
    }

    nonisolated func recordingOutput(_ recordingOutput: SCRecordingOutput, didFailWithError error: Error) {
        nonisolated(unsafe) let output = recordingOutput
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.partFinished(output, error: error) }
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
        if lastError == nil { lastError = error }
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
