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
    private var machine = RecordingMachine()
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

    init(hub: ActivityHub, tray: TrayFeature) {
        self.hub = hub
        self.tray = tray
        hub.everySecond { [weak self] now in self?.tick(now) }
        recorder.onFailure = { [weak self] _ in self?.failed() }
    }

    /// Counting down or recording: breaks hold, and a new recording cannot start.
    var isActive: Bool { machine.phase != .idle }
    var isRecording: Bool { if case .recording = machine.phase { return true } else { return false } }

    func start(display: CaptureDisplay, rect: CGRect?) {
        guard machine.phase == .idle else { return }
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
            if let file = try? await recorder.stop() { try? FileManager.default.removeItem(at: file) }
            machine.finished()
            hideBubble()
            cameraOn = false
            peek("Recording discarded", nil, "trash.fill")
        }
    }

    /// The bubble appeared (perhaps after its permission prompt): put it in a recording already running.
    func bubbleShown() {
        recorder.refreshFilter()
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
        case .end(let duration):
            hub.send(.remove(id: Self.activityID))
            controlsShown = false
            finish(duration: duration)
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
                return
            }
            if case .end(let duration) = machine.started(now: Date()) {
                finish(duration: duration)
            } else {
                publish(Date())
            }
        }
    }

    private func finish(duration: TimeInterval) {
        Task { @MainActor in
            defer {
                machine.finished()
                hideBubble()
                cameraOn = false
            }
            guard let file = try? await recorder.stop(),
                  let item = tray.addRecording(file, name: file.lastPathComponent),
                  let stored = tray.fileURL(for: item) else {
                peek("Recording failed", nil, "exclamationmark.triangle.fill")
                return
            }
            var copied = false
            if copyAfterRecording() {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([stored as NSURL])
                copied = true
            }
            onFinished(item, stored, duration, copied)
        }
    }

    /// The stream stopped on its own (a display went away): keep what was recorded.
    private func failed() {
        if case .end(let duration) = machine.stop(now: Date()) {
            hub.send(.remove(id: Self.activityID))
            finish(duration: duration)
        }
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
