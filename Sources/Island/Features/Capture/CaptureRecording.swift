import AppKit
import AVFoundation
import IslandCore
import os

/// The screen recording flow (2026-10-26 spec): a 3 second countdown in the island, the recording with a red dot and
/// the elapsed time, and on stop the file into the tray and onto the clipboard. Owned by `CaptureFeature`.
@MainActor
final class RecordingFlow: ObservableObject {
    static let activityID = "capture.record"
    static let countdown: TimeInterval = 3
    static let tintHex = "#FF453A"

    private let hub: ActivityHub
    private let tray: TrayFeature
    private let recorder = ScreenRecorder()
    /// Every way in and out of `.recording` passes here (a stop, a discard, a stream that failed, a quit), so live
    /// markup is never left on screen after a recording ends ("never leave Isaac stuck in drawing mode", 2026-12-21).
    private var machine = RecordingMachine() {
        didSet {
            let wasRecording: Bool
            if case .recording = oldValue.phase { wasRecording = true } else { wasRecording = false }
            guard wasRecording != isRecording else { return }
            onLiveChanged(isRecording ? target : nil)
        }
    }
    private var target: (display: CaptureDisplay, rect: CGRect?)?
    private var fileURL: URL?
    /// Whether this recording takes the microphone: settled at the start, after any prompt (final review I2); the
    /// controls' Mic button changes it while recording.
    @Published private(set) var useMicrophone = false
    /// The face bubble is on screen.
    @Published private(set) var cameraOn = false
    /// The controls card shows (the pointer is over the island, or the pill was clicked) instead of the small pill.
    @Published private(set) var controlsShown = false
    /// Seconds recorded so far, for the controls card.
    @Published private(set) var elapsed: TimeInterval = 0
    /// Set by `CaptureFeature`: whether a finished recording goes on the clipboard, and how to show it.
    var copyAfterRecording: () -> Bool = { true }
    var onFinished: (TrayItem, URL, TimeInterval, Bool) -> Void = { _, _, _, _ in }
    /// A short notice above the recording's own activity: title, subtitle, symbol.
    var peek: (String, String?, String) -> Void = { _, _, _ in }
    /// Shows or hides the face bubble on a display (the countdown shows it so it can be placed first).
    var showBubble: (CaptureDisplay, CGRect?) -> Void = { _, _ in }
    var hideBubble: () -> Void = {}
    /// The recorded display and area once the recording runs, nil when it ends by any path (live markup, 2026-12-21).
    var onLiveChanged: ((display: CaptureDisplay, rect: CGRect?)?) -> Void = { _ in }

    init(hub: ActivityHub, tray: TrayFeature) {
        self.hub = hub
        self.tray = tray
        hub.everySecond { [weak self] now in self?.tick(now) }
        recorder.onFailure = { [weak self] error in self?.failed(error) }
    }

    /// Counting down or recording: breaks hold, and a new recording cannot start.
    var isActive: Bool { machine.phase != .idle }
    var isRecording: Bool { if case .recording = machine.phase { return true } else { return false } }
    /// What the record shortcut does now; `.busy` while the last take is still being written.
    var shortcut: RecordingShortcut { machine.shortcut }
    /// Whether `url` is a file of the recording under way (its parts and their join), which the leftover sweep never
    /// touches.
    func isCurrent(_ url: URL) -> Bool {
        isActive && (url == fileURL || recorder.files.contains(url))
    }

    /// Run once nothing is recording or being written (the quit waits on it).
    private var idleWaiters: [() -> Void] = []

    func start(display: CaptureDisplay, rect: CGRect?) {
        guard machine.phase == .idle, hasRoom() else { return }
        target = (display, rect)
        machine.start(now: Date(), countdown: Self.countdown)
        settleMicrophone()
        cameraOn = Prefs.bool(.captureRecordCamera)
        if cameraOn { showBubble(display, rect) }
        controlsShown = false
        elapsed = 0
        publish(Date())
    }

    // MARK: Controls (2026-10-26: "quickly stop the recording and access the controls")

    /// Shows the controls card while recording; the small pill otherwise.
    func showControls(_ shown: Bool) {
        guard isRecording, controlsShown != shown else { return }
        controlsShown = shown
        publish(Date())
    }

    func toggleMicrophone() {
        guard isRecording else { return }
        let next = !useMicrophone
        Task { @MainActor in
            if await recorder.setMicrophone(next) { useMicrophone = next } else {
                peek("Microphone unavailable", "It can be turned on for the next recording", "mic.slash.fill")
            }
        }
    }

    func toggleCamera() {
        guard isRecording, let target else { return }
        cameraOn.toggle()
        if cameraOn { showBubble(target.display, target.rect) } else {
            hideBubble()
            recorder.refreshFilter()
        }
    }

    /// Stops and throws the take away: nothing goes in the tray.
    func discard() {
        guard case .end = machine.stop(now: Date()) else { return }
        hub.send(.remove(id: Self.activityID))
        controlsShown = false
        Task { @MainActor in
            for file in (try? await recorder.stop(join: false)) ?? [] { try? FileManager.default.removeItem(at: file) }
            machine.finished()
            hideBubble()
            cameraOn = false
            peek("Recording discarded", nil, "trash.fill")
            settle()
        }
    }

    /// At least 2 GB free where the recording is written, checked before the countdown (stress test item 4).
    func hasRoom() -> Bool {
        let values = try? FileManager.default.temporaryDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard RecordingSpace.allowsStart(freeBytes: values?.volumeAvailableCapacityForImportantUsage) else {
            peek("Not enough disk space", "Recording needs 2 GB free", "externaldrive.badge.xmark")
            return false
        }
        return true
    }

    /// Quitting (stress test item 1): a countdown is cancelled, a recording is stopped and kept in the tray, and `done`
    /// runs once nothing is left being written.
    func finishForQuit(_ done: @escaping () -> Void) {
        switch machine.quit {
        case .now:
            done()
        case .cancel:
            stop()
            done()
        case .stop:
            idleWaiters.append(done)
            stop()
        case .wait:
            idleWaiters.append(done)
        }
    }

    /// Runs what waits for the recorder to be free, once it is.
    private func settle() {
        guard machine.phase == .idle, !idleWaiters.isEmpty else { return }
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter() }
    }

    /// The bubble appeared (perhaps after its permission prompt): put it in a recording already running.
    func bubbleShown() {
        recorder.refreshFilter()
    }

    /// The live marks window appeared: put it in the recording, and again shortly after in case ScreenCaptureKit had
    /// not seen the new window yet (2026-12-21). `refreshFilter` does nothing once the recording has stopped.
    func marksShown() {
        recorder.refreshFilter()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            MainActor.assumeIsolated { self?.recorder.refreshFilter() }
        }
    }

    private func settleMicrophone() {
        let status: RecordingInputs.Permission
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized: status = .allowed
        case .notDetermined: status = .notAsked
        default: status = .denied
        }
        switch RecordingInputs.microphone(wanted: Prefs.bool(.captureRecordMicrophone), status: status) {
        case .use:
            useMicrophone = true
        case .skip:
            useMicrophone = false
        case .skipAndWarn:
            useMicrophone = false
            peek("Microphone not allowed", "Recording without it", "mic.slash.fill")
        case .ask:
            // The prompt shows during the countdown; an answer after the start applies to the next recording.
            useMicrophone = false
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if granted, self.machine.phase != .idle, case .countdown = self.machine.phase {
                            self.useMicrophone = true
                        } else if !granted {
                            self.peek("Microphone not allowed", "Recording without it", "mic.slash.fill")
                        }
                    }
                }
            }
        }
    }

    /// Cancels the countdown, or stops the recording and keeps it. While the recorder is still starting, the stop
    /// waits for it and then stops at once (final review C1).
    func stop() {
        switch machine.stop(now: Date()) {
        case .cancelled:
            hideBubble()
            hub.send(.remove(id: Self.activityID))
            settle()
        case .end(let duration):
            hub.send(.remove(id: Self.activityID))
            controlsShown = false
            finish(duration: duration, reason: .stopped)
        default:
            if machine.phase == .stopRequested { hub.send(.remove(id: Self.activityID)) }
        }
    }

    private func tick(_ now: Date) {
        if machine.tick(now: now) == .begin { begin() }
        publish(now)
    }

    private func begin() {
        guard let target else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RecordingNaming.trayName(at: Date()))
        fileURL = url
        Task { @MainActor in
            do {
                try await recorder.start(display: target.display, rect: target.rect, microphone: useMicrophone,
                                         systemAudio: Prefs.bool(.captureRecordSystemAudio), to: url)
            } catch {
                Logger(subsystem: "com.4thstreet.island", category: "record")
                    .error("record.startFailed \(String(describing: error), privacy: .public)")
                machine.startFailed()
                hideBubble()
                hub.send(.remove(id: Self.activityID))
                peek("Recording failed", nil, "exclamationmark.triangle.fill")
                settle()
                return
            }
            if case .end(let duration) = machine.started(now: Date()) {
                finish(duration: duration, reason: .stopped)
            } else {
                publish(Date())
            }
        }
    }

    /// Stops the recorder, keeps the take only if it plays (stress test item 4), and says why it ended when it did not
    /// end cleanly. A take that plays but cannot go in the tray is shown in Finder instead.
    private func finish(duration: TimeInterval, reason: RecordingStopReason) {
        let display = target?.display
        Task { @MainActor in
            defer {
                machine.finished()
                hideBubble()
                cameraOn = false
                settle()
            }
            let files = (try? await recorder.stop()) ?? []
            let file = files.first
            // Parts that could not be joined: none is lost, the others go in the tray beside the first (2026-12-28).
            let extras = Array(files.dropFirst())
            defer {
                for extra in extras { _ = tray.addRecording(extra, name: extra.lastPathComponent) }
                if !extras.isEmpty {
                    let text = RecordingTake.unjoinedPeek(parts: files.count)
                    peek(text.title, text.subtitle, "exclamationmark.triangle.fill")
                }
            }
            var reason = reason
            if reason == .stopped, let error = recorder.lastError { reason = Self.reason(for: error, display: display) }
            var check: (plays: Bool, seconds: Double?) = (false, nil)
            if let file { check = await Self.inspect(file) }
            guard let file, check.plays else {
                // An unplayable file stays in the temporary folder: if it plays by the next launch, the sweep keeps it.
                showReason(reason, kept: false)
                return
            }
            guard let item = tray.addRecording(file, name: file.lastPathComponent), let stored = tray.fileURL(for: item) else {
                NSWorkspace.shared.activateFileViewerSelecting([file])
                peek("Could not add it to the tray", "Shown in Finder", "exclamationmark.triangle.fill")
                return
            }
            var copied = false
            if copyAfterRecording() {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([stored as NSURL])
                copied = true
            }
            onFinished(item, stored, RecordingLength.shown(fileSeconds: check.seconds, wallSeconds: duration), copied)
            if reason.needsPeek(kept: true) { showReason(reason, kept: true) }
        }
    }

    private func showReason(_ reason: RecordingStopReason, kept: Bool) {
        let text = reason.peek(kept: kept)
        peek(text.title, text.subtitle, kept ? "exclamationmark.triangle.fill" : "xmark.octagon.fill")
    }

    /// The stream stopped on its own (a display went away, the disk filled, macOS stopped it): keep what was recorded
    /// and say why.
    private func failed(_ error: Error) {
        let reason = Self.reason(for: error, display: target?.display)
        if case .end(let duration) = machine.stop(now: Date()) {
            hub.send(.remove(id: Self.activityID))
            controlsShown = false
            finish(duration: duration, reason: reason)
        }
    }

    private static func reason(for error: Error, display: CaptureDisplay?) -> RecordingStopReason {
        let present = display.map { display in CaptureEngine.displays().contains { $0.id == display.id } } ?? true
        return RecordingStopReason.classify(errors: ScreenRecorder.chain(error), displayPresent: present,
                                            stoppedBySystem: ScreenRecorder.stoppedBySystem(error))
    }

    /// Whether a recording plays, and its length, as AVFoundation reads the file.
    static func inspect(_ url: URL) async -> (plays: Bool, seconds: Double?) {
        let asset = AVURLAsset(url: url)
        guard let (playable, duration) = try? await asset.load(.isPlayable, .duration) else { return (false, nil) }
        return (RecordingFile.plays(isPlayable: playable, seconds: duration.seconds), duration.seconds)
    }

    private func publish(_ now: Date) {
        let subtitle: String
        let symbol: String
        switch machine.phase {
        case .countdown(let endsAt):
            subtitle = "Record in \(max(1, Int(endsAt.timeIntervalSince(now).rounded(.up))))"
            symbol = "record.circle"
        case .recording(let startedAt):
            elapsed = now.timeIntervalSince(startedAt)
            subtitle = RecordingText.elapsed(elapsed)
            symbol = "record.circle.fill"
        default:
            return
        }
        hub.send(.upsert(LiveActivity(id: Self.activityID, kind: .screenshot,
                                      presentation: controlsShown ? .card : .compact, startedAt: now,
                                      subtitle: subtitle, symbol: symbol, tintHex: Self.tintHex, priority: 97,
                                      clickActionable: true)))
    }
}
