# Screen Recording Implementation Plan

> Executed inline (Isaac: "just start", 2026-10-26). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Full screen and area recordings to MP4 with microphone, system audio and a face bubble, started from the
capture menu or ⌥⇧7, stopped from the island, landing in the tray and on the clipboard.

**Architecture:** IslandCore holds the pure parts (the recording state machine, output size, naming, text, the record
action and its prefs), tested first. The app adds `ScreenRecorder` (an `SCStream` with `SCRecordingOutput`),
`CameraBubble` (a floating `AVCaptureVideoPreviewLayer` window), and recording flows in `CaptureFeature`.

**Spec:** `docs/superpowers/specs/2026-10-26-screen-recording-design.md`

## Global Constraints

- macOS 15 or later; no new dependencies. Copy has no em or en dashes.
- MP4, H.264 video, AAC audio, 30 fps, the display's point size, even dimensions, pointer shown.
- Island windows are never recorded except the face bubble.
- Island never changes a macOS permission for Isaac.

## Review Focus

1. A break comes due while recording: it waits. (Task 3, a debug break while a debug recording runs.)
2. Stopping a recording within its first second: a playable file or a clean "too short" peek, never a hang.
   (Task 2.)
3. Microphone or camera permission denied: the recording goes on without it. (Task 2 and Task 5 logs.)
4. A 5K display: the file is 2560 by 1440, not 5120 by 2880. (Task 2, read back with AVFoundation.)
5. The clipboard holds the file so Slack uploads it, not a path string. (Task 6, read the pasteboard types.)

---

### Task 1: The pure parts (IslandCore)

Files: create `Sources/IslandCore/Capture/Recording.swift`; modify `CaptureShortcut.swift` (`CaptureAction.record`,
default ⌥⇧7 = key code 0x1A), `PrefKey.swift` (`captureRecordMicrophone` "capture.record.microphone",
`captureRecordSystemAudio` "capture.record.systemAudio", `captureRecordCamera` "capture.record.camera",
`captureShortcutRecord` "capture.shortcut.record", stored `captureBubbleOrigin` "capture.bubble.origin"),
`SettingsPage.swift` (placements on Capture); tests in `Tests/IslandCoreTests/RecordingTests.swift` and the settings
page tests.

Produces:
- `RecordingPhase` (`.idle`, `.countdown(endsAt:)`, `.recording(startedAt:)`, `.finishing`) and
  `RecordingMachine` with `start(now:countdown:)`, `tick(now:) -> RecordingEvent?` (`.begin` when the countdown ends),
  `stop(now:) -> RecordingEvent?` (`.cancelled` during the countdown, `.end(duration:)` while recording, nil
  otherwise), `finished()`.
- `RecordingSize.pixels(forPoints:) -> (width: Int, height: Int)`: rounded to even, at least 2.
- `RecordingNaming.trayName(at:)`: "Island Recording 2026-10-26 at 10.03.22.mp4".
- `RecordingText.elapsed(_:)` ("0:07", "1:42", "1:02:03"), `RecordingText.detail(duration:bytes:copied:)`
  ("1:42 · 24 MB · Copied").

Tests (write first, watch them fail): every phase transition including stop during the countdown and stop while
idle; even rounding (1710.5 → 1710, 1107 → 1108, 1 → 2); the name format with a fixed date; elapsed text at 7 s,
102 s, 3723 s; detail text with and without "Copied" and with bytes under 1 MB ("0.4 MB"); the record shortcut's
default and display "⌥⇧7"; the new prefs' placements.

### Task 2: ScreenRecorder and a probe

Files: create `Sources/Island/Features/Capture/ScreenRecorder.swift`; modify `DebugRouter.swift`
(`record=start&seconds=N&area=x,y,w,h`), `Resources/Info.plist` (`NSMicrophoneUsageDescription`: "Island records your
voice with your screen recordings.", `NSCameraUsageDescription`: "Island shows your camera in a bubble on your screen
recordings.").

`ScreenRecorder` (main actor): `start(display:rect:microphone:systemAudio:to:) async throws`, `stop() async throws ->
URL`, `onFailure`. It builds the `SCContentFilter` with every Island window excluded except windows tagged as the
bubble, an `SCStreamConfiguration` (point size from Task 1, 30 fps, cursor, `capturesAudio`,
`excludesCurrentProcessAudio`, `captureMicrophone`), adds an `SCRecordingOutput` (MP4, H.264) and starts. Logs to
`os.Logger` category "record".

Verify: a debug recording of 5 s full screen and one of an area, read back with an AVFoundation script (duration,
video size, audio tracks); a stop at 0.5 s (Review Focus 2); the 5K size (Review Focus 4) if the Studio Display is
the main display.

### Task 3: Recording in the island

Files: modify `CaptureFeature.swift` (menu items, the record action, countdown and live activity, stop), add
`Sources/Island/Features/Capture/CaptureRecording.swift` for the recording flow, `BreaksFeature.swift` (a hold while
recording through the existing smart pause), `AppModel.swift` (a click on the recording activity stops it; on the
countdown cancels it).

Verify: crops of the island showing "Recording in 3" and the red dot with elapsed time; a click stop via the debug
route; a break due during a recording waits (Review Focus 1).

### Task 4: Record an area

Reuse the area overlay: `startArea(purpose: .record)` hands the rect to the recording flow instead of a screenshot.
Verify with a debug area and with the overlay's Return key path.

### Task 5: The face bubble

Files: create `Sources/Island/Features/Capture/CameraBubble.swift`: a borderless, round, 180 pt `NSPanel` at
`.floating` level on all Spaces, an `AVCaptureSession` with the default front camera into an
`AVCaptureVideoPreviewLayer` (mirrored), draggable, its origin saved to `capture.bubble.origin`. Shown at the start
of the countdown, hidden after the recording stops. Its window is the one Island window the recording includes.
Verify: a crop of the bubble; a recording's first frame shows it; camera denied logs and records without it.

### Task 6: The card, the tray and the clipboard

Files: `TrayFeature.swift` (`addRecording(_ file: URL, name:) -> TrayItem?`, moving the file in),
`CaptureFeature.swift` and `CaptureCardView.swift` (a recording card: first frame thumbnail from
`AVAssetImageGenerator`, title "Recording", detail from Task 1, Copy writes the file URL to the pasteboard, Open uses
QuickTime Player, no Edit or Pin).
Verify: the pasteboard holds `public.file-url` for the recording (Review Focus 5); a card crop.

### Task 7: Settings

Capture page: a "Recording" group with Microphone, System audio and Camera switches and the record shortcut row.
Verify with the page crop and the prefs read back.

### Task 8: Final check

`swift test`, install, `check-shared-assets.sh`, Isaac's hands-on pass (a feedback recording with the mic and a client
how-to with system audio, mic and bubble), one fresh whole-branch review on the most capable model, then ask to merge.
