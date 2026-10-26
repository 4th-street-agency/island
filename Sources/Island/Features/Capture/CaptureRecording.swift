import AppKit
import IslandCore

/// The screen recording flow (2026-10-26 spec): a 3 second countdown in the island, the recording with a red dot and
/// the elapsed time, and on stop the file into the tray and onto the clipboard. Owned by `CaptureFeature`.
@MainActor
final class RecordingFlow {
    static let activityID = "capture.record"
    static let countdown: TimeInterval = 3
    static let tintHex = "#FF453A"

    private let hub: ActivityHub
    private let tray: TrayFeature
    private let recorder = ScreenRecorder()
    private var machine = RecordingMachine()
    private var target: (display: CaptureDisplay, rect: CGRect?)?
    private var fileURL: URL?
    /// Set by `CaptureFeature`: whether a finished recording goes on the clipboard, and how to show it.
    var copyAfterRecording: () -> Bool = { true }
    var onFinished: (TrayItem, URL, TimeInterval, Bool) -> Void = { _, _, _, _ in }
    var peek: (String, String) -> Void = { _, _ in }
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
        if Prefs.bool(.captureRecordCamera) { showBubble(display, rect) }
        publish(Date())
    }

    /// Cancels the countdown, or stops the recording and keeps it.
    func stop() {
        switch machine.stop(now: Date()) {
        case .cancelled:
            hideBubble()
            hub.send(.remove(id: Self.activityID))
        case .end(let duration):
            hub.send(.remove(id: Self.activityID))
            finish(duration: duration)
        default:
            break
        }
    }

    private func tick(_ now: Date) {
        if machine.tick(now: now) == .begin { begin() }
        if machine.phase != .idle && machine.phase != .finishing { publish(now) }
    }

    private func begin() {
        guard let target else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(RecordingNaming.trayName(at: Date()))
        fileURL = url
        Task { @MainActor in
            do {
                try await recorder.start(display: target.display, rect: target.rect,
                                         microphone: Prefs.bool(.captureRecordMicrophone),
                                         systemAudio: Prefs.bool(.captureRecordSystemAudio), to: url)
            } catch {
                machine.finished()
                hideBubble()
                hub.send(.remove(id: Self.activityID))
                peek("Recording failed", "exclamationmark.triangle.fill")
            }
        }
    }

    private func finish(duration: TimeInterval) {
        Task { @MainActor in
            defer {
                machine.finished()
                hideBubble()
            }
            guard let file = try? await recorder.stop(),
                  let item = tray.addRecording(file, name: file.lastPathComponent),
                  let stored = tray.fileURL(for: item) else {
                peek("Recording failed", "exclamationmark.triangle.fill")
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
            subtitle = RecordingText.elapsed(now.timeIntervalSince(startedAt))
            symbol = "record.circle.fill"
        default:
            return
        }
        hub.send(.upsert(LiveActivity(id: Self.activityID, kind: .screenshot, presentation: .compact, startedAt: now,
                                      subtitle: subtitle, symbol: symbol, tintHex: Self.tintHex, priority: 97)))
    }
}
