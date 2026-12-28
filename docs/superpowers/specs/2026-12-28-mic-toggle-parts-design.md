# Mic button keeps the whole recording

Isaac, 2026-12-28 (relayed by the coordinator): "yes, fix the Mic button next". The fix suggested in `HANDOFF.md`
section 2 (save the video in parts and join them at the end) is Claude's call, as is the wording of the new peek.

## The fault

The controls card's Mic button sends the new setting through `SCStream.updateConfiguration`. Apple's `SCStream.h`:
"In case client update the stream configuration during recording, recording will be stopped as well." The MP4 ends at
the press with no error, while Island goes on showing a recording. Everything after the first Mic press is lost. In
0.10.16 and earlier; never measured with the microphone itself, because that records the room.

Second fault: when the file finishes on its own, `recordingOutputDidFinishRecording` only notes it. Nothing tells
Isaac, and the island keeps counting.

## Goals

- A Mic press during a recording keeps everything: the video before and after the press ends up in one MP4 in the
  tray, with the microphone's sound only where it was on.
- How: each press closes the current part (`removeRecordingOutput`), changes the microphone
  (`updateConfiguration`), and starts the next part on the same running stream (`addRecordingOutput`, which "Starts
  Recording if stream is already capturing", `SCStream.h`). At the stop, the parts are joined without re-encoding.
- A recording with no Mic press is written exactly as today: one file, no join.
- A part ending on its own while Island still records (not a stop, not a Mic press) ends the recording, keeps what was
  recorded, and says so: "Recording ended early", "Kept what was recorded". When a stream error arrives with it (a
  display unplugged, macOS's own stop control), that reason wins, as today.
- If the parts cannot be joined, none is lost: the first goes to the card and the clipboard as usual, the others into
  the tray, with the peek "Saved in N parts", "They could not be joined".

## Non-goals

- No gap-free switch. The video jumps over the moment of the switch (expected well under half a second; the live
  check measures it). A long still stretch becomes many one-frame edits (30 a second); fine for minutes, not tuned for
  hours. Recording the microphone separately would avoid it, but needs its own capture and sync.
- No change to how the microphone is chosen before a recording.
- Camera and live markup are untouched: they only change the filter, which does not end the file.

## Design

IslandCore (tested):

- `RecordingTake`: the parts of one recording by file name, which one is being written, and what a finished part
  means. Part 1 is the recording's own name; part n is "Island Recording ... part n.mp4", so a crash leaves files the
  launch sweep recovers. A part that finishes while it is the newest, with no stop under way, is `.endedEarly`; any
  other finish is expected. At the end: one part means that file, more mean a join.
- `RecordingJoin.plan`: where each part's video and audio tracks go in one composition. Parts follow each other, each
  as long as its longest track: a still screen writes no frames, so cutting to the video would drop what the
  microphone heard just after a press (second audit). Where a part has sound but no pictures, the last picture is
  shown again, one frame repeated as plain edits (a passthrough export refuses a stretched edit, measured in the
  tests). Audio tracks of the same format share a composition track; a new format gets its own. So system sound and
  the microphone stay apart when their formats differ (channels, rate or codec); if ScreenCaptureKit writes both alike,
  they may share a track across parts, which the live check L2 shows with ffprobe. Silences between are explicit empty
  ranges. Times that are not numbers are skipped, and rounding never lets one part's sound overlap the next.
- `RecordingJoiner`: builds an `AVMutableComposition` from the plan and exports it with the passthrough preset, in
  IslandCore so tests join real H.264 and AAC files. Parts that do not play are left out, left on disk and counted; a
  first part that does not play moves aside to "... part 1.mp4" before the join takes its name.
- `RecordingError.endedEarly` and `RecordingStopReason.endedEarly` with its peek, and the peeks for parts left
  unjoined ("Saved in N parts") or lost ("Part of the recording was lost").

App:

- `ScreenRecorder.setMicrophone` runs the switch above, one at a time. A stop during a switch waits for it, and a switch
  that a stop overtook starts no new part. If the new part cannot be added, the recording ends with what it has.
- `ScreenRecorder.stop` waits for every part to finish (and for a switch, at most 5 s), then returns the files: one
  when joined (or when there was one part), several when the join failed. It holds every output until the stop.
- One peek at a time, in this order: why the recording ended, a lost part, parts left unjoined. A stop that overtakes
  a Mic switch shows no Mic peek. Turning the microphone on asks for permission if it was never asked.
- The launch sweep skips every file of a running recording, not only the first, until they are in the tray. The join
  is written as "Joining Island Recording ...", which the sweep never takes.
- Debug route `record=mic` presses the Mic button, for the live check.

## Live check

`tools/live-checks/mic-recording.sh` on the Mac Isaac sits at, with his OK, because it records the room: a 12 s
recording with two Mic presses; the MP4's length must match `record.started` to the stop within half a second plus the
measured switch gaps, the last seconds must be in it, and the sound must cover the stretch with the microphone on.
`tools/live-checks/segment-probe.swift` checks the switch itself with system sound only, no microphone.
