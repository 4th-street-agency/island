# Island Capture, piece 4: screen recording

Date: 2026-10-26. Status: Isaac said "just start" (2026-10-26); the calls below are mine unless marked as his.

## Why

Isaac records his screen for two things (his words, 2026-10-26):

1. **Feedback for Claude and agents:** context on a project he is working on, usually a full screen capture with
   audio, or a specific area with audio. A bug repro he drops in Slack is the typical case.
2. **Videos for clients:** a how-to on making a change, or an explanation of a topic. Full screen, with device
   (system) audio and his voice, and a floating bubble of his face talking, Loom style.

Both end the same way: a video file he can paste or drag into Slack straight away.

## Goals

- Record the full screen (the display under the pointer) or an area, to MP4.
- Microphone, system audio and the face bubble, each on or off, remembered.
- Start from the capture menu or a shortcut; stop from the island or the same shortcut.
- The finished recording lands in the tray, its file goes on the clipboard (so ⌘V in Slack uploads it), and the capture
  card shows it with Copy, Save, Open, Delete and drag-out.

## Non-goals (later rounds)

Window recording, pause and resume, trimming, GIF export, click and keystroke overlays, a webcam-only mode, uploading
or share links, drawing on the screen while recording.

## Anti-goals

- A recording that looks wrong in the places people watch it: unreadable text, out-of-sync audio, a file Slack will
  not play.
- Island's own island, menus or break screen in the recording.
- A break screen interrupting a recording.

## How it works (my calls)

- **Engine:** ScreenCaptureKit, like Island's screenshots: an `SCStream` with an `SCRecordingOutput` (macOS 15) that
  writes the MP4 itself. System audio from the stream (`capturesAudio`, Island's own audio left out), the microphone
  from the same stream (`captureMicrophone`, macOS 15). H.264 video and AAC audio in an MP4, which Slack, browsers and
  QuickTime all play.
- **Size:** recorded at the display's point size (a 5K Studio Display records at 2560 by 1440; the MacBook at its 1710
  by 1107 points), 30 frames a second, the pointer shown. Text stays readable and a minute is tens of megabytes, not
  hundreds. Dimensions are rounded to even numbers, which H.264 needs.
- **Area:** the existing area overlay (the one ⌥⇧4 uses) picks the rectangle; the recording is that rectangle at
  point size.
- **What is left out:** every Island window except the face bubble. The pointer is in.
- **Face bubble:** a round, 180 pt floating window of the front camera, mirrored, with a soft shadow, bottom left of
  the recorded display (inside the area for an area recording). It is a real window on screen, so the recording picks
  it up, the way Loom does. It can be dragged anywhere and stays where it was put for next time. It shows during the
  countdown so it can be placed before recording starts.
- **Starting:** a 3 second countdown in the island ("Record in 3", short enough for the pill), which a click on the island cancels.
- **While recording:** the island shows a red dot and the elapsed time ("0:42"). A click on it, or the record shortcut
  again, stops. Breaks hold while recording, the way they hold during a call.
- **Shortcut:** ⌥⇧7 starts a full screen recording, and stops any recording. The capture menu (⌥⇧5) gains "Record
  Screen", "Record Area", and three switches: Microphone, System Audio, Camera.
- **After stopping:** "Island Recording 2026-10-26 at 10.03.22.mp4" goes into the tray; the file goes on the clipboard
  when "Copy after capture" is on; the card shows the first frame, "Recording", and "1:42 · 24 MB · Copied", with Copy
  (the file), Save (to the save folder), Open (in QuickTime Player), Delete and drag-out. Edit and Pin do not apply.
- **Permissions:** Screen Recording (already asked for by Capture), Microphone and Camera (asked the first time each
  is used; Info.plist gains `NSMicrophoneUsageDescription` and `NSCameraUsageDescription`). Without the microphone or
  camera permission, the recording goes on without that part and a peek says which.
- **Settings:** the Capture page gains a Recording group with the three switches and the record shortcut.
- **Errors:** the stream fails to start or stops with an error: a peek "Recording failed" and any partial file is kept
  in the tray if it plays. The display the recording is on goes away: the recording stops and is kept.

## Left to the builder

The bubble's exact shadow and border, the countdown's look (reuse the capture timer's), how the card shows a video's
first frame, and the order of the new menu items.
