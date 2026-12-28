# Mic Button Keeps The Whole Recording: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** A Mic press during a recording no longer cuts the MP4 short, and a file that ends on its own ends the
recording with a peek.

**Architecture:** One `SCStream` for the whole recording; each Mic press swaps its `SCRecordingOutput` for a new file
around the configuration change. IslandCore owns the bookkeeping (`RecordingTake`), the join layout
(`RecordingJoin`) and the new stop reason. The app runs the switch, and joins the parts with a passthrough export.

**Spec:** `docs/superpowers/specs/2026-12-28-mic-toggle-parts-design.md`.

## Rulings

- Isaac, 2026-12-28: fix the Mic button next. Do not merge, release, install or touch `~/.claude/settings.json`
  without his word.
- Claude's calls: parts and a join (the handoff's suggestion) over a separate microphone capture; the peeks' wording;
  the `record=mic` debug route stays in the app, like `record=controls`.
- No em or en dashes in code, comments, user text, commits or the changelog.

## Tasks

### Task 1: `RecordingTake` (IslandCore, test first)

- [x] Tests in `Tests/IslandCoreTests/RecordingTakeTests.swift`: part names; a switch adds a part; a finish of an old
  part, or any finish during a stop, is expected; a finish of the newest part otherwise is `.endedEarly`; a failed
  switch drops the new part; a switch during a stop does nothing; `allFinished`; the ending.
- [x] `Sources/IslandCore/Capture/RecordingTake.swift`.

### Task 2: `RecordingJoin.plan` (IslandCore, test first)

- [x] Tests: parts follow each other on the video timeline; a video track that starts late is placed from its own
  start; audio is cut to its part's video and keeps its offset; same format shares a track, a new format gets one;
  gaps are explicit; a part with no video is skipped.

### Task 3: Ended early (IslandCore, test first)

- [x] `RecordingError.endedEarly`; `RecordingStopReason.endedEarly`, classified after disk full, a missing display
  and macOS's own stop; peek "Recording ended early", "Kept what was recorded" / "Nothing could be kept".

### Task 3b: `RecordingJoiner` on real files (IslandCore, test first)

- [x] `Tests/IslandCoreTests/RecordingJoinerTests.swift` writes H.264 and AAC parts with `AVAssetWriter` and joins
  them: three parts with a mono track only in the middle (one 4 s video, a stereo and a mono track, the parts gone);
  sound longer than the pictures (all 4 s of sound kept, the picture held); a part without sound; a part that does not
  play (left out, left on disk, named); a first part that does not play (moved aside); one part that plays.

### Task 4: App

- [x] `ScreenRecorder`: parts, the switch, per-part finish tracking, the early end (0.3 s grace so a stream error that
  comes with it wins), `stop` returns `[URL]`, `files`.
- [x] `RecordingJoiner` (moved to IslandCore after the first audit): holds each part's asset, skips parts that do not
  play, builds the composition from the plan, exports with `AVAssetExportPresetPassthrough`, removes the joined parts
  once the join plays.
- [x] `RecordingFlow`: extra files go to the tray with the "Saved in N parts" peek; discard removes every file;
  `isCurrent(_:)` for the sweep; `CaptureFeature.recoverRecordings` uses it.
- [x] `DebugRouter`: `record=mic`.
- [x] `CHANGELOG.md` under `## Unreleased`.

### Task 5: Gate

- [x] `swift build`, full `swift test`.
- [x] Independent audit of the diff, and the verify panel. First round (8b7c069): audit FAIL, panel "fix first".
  Fixed: assets and outputs held, lost parts reported, peeks in one order, no Mic peek after a stop, a second Mic press
  asks for the opposite, permission asked when turning it on, stop waits at most 5 s for a switch, no switch on an ended
  stream or after an early end, `beginStop` before the wait, the join's temporary name, files protected until in the
  tray, times that are not numbers. Left open: whether system sound and the microphone share a format (L2 shows it).
- [x] Second audit on a20a96e: PASS WITH FINDINGS, 10 of 11 first-round items fixed, the stop wait partly. Fixed
  after it: parts are planned over all their tracks with the last picture repeated (a passthrough export refused a
  stretched edit in the test), a stuck switch no longer makes the stop wait out 10 s, late callbacks carry their output,
  a first part that does not play moves aside before the join takes its name, Mic presses run one after another with
  the permission prompt. Left: a crash mid-join leaves a "Joining ..." file the sweep does not remove (nit).

- [x] Third audit on cdff739: PASS WITH FINDINGS. Fixed after it: a part whose first frame comes late (still screen
  after a press) now holds the last picture instead of showing none (the loader reads pictures from the video's edits,
  not its `timeRange`; a real-file test fails on the old loader); a Mic press waiting on the permission prompt, or
  queued in the recorder, never acts on a later recording; a test for sound far from the pictures. Measured by the
  audit: the export merges repeated frames (2 edits for a 302 s still stretch); the join takes 0.4 s for a 300 s still
  stretch and 6.5 s for 1800 s (left as is). `clip-info.swift` replaces ffmpeg in L2, which the mini lacks.

## Live checks (not run yet)

Isaac, 2026-12-28: "run the test on the mini tonight at 6 pm". His OK covers installing this branch on the Mac mini and
running the checks there; not merge, release, the MacBook or `~/.claude/settings.json`. On the mini, L1 cannot run
(the agent's process has no Screen Recording permission) and L3 needs his hands. L2 needs Island itself to hold Screen
Recording and Microphone on the mini, which could not be read from here; the script stops and says so if either is
missing. A build from this branch keeps the grants: same bundle id and the same Apple Development certificate.


- [ ] L1 `tools/live-checks/segment-probe.swift`: one stream, system sound on, two output swaps 2 s apart. Expected:
  three parts, each about 2 s, none `FAILED`, no `STREAM STOPPED`. Records no microphone.
- [ ] L2 `tools/live-checks/mic-recording.sh` (records the room): microphone off at the start, `record=mic` at 3 s and
  7 s, stop at 12 s. The MP4's length matches `record.started` to the stop within 0.5 s plus the logged switch gaps,
  and its sound covers 3 s to 7 s. Run it once more with `FLICKER=0` (a still screen) and speak right after the first
  press: the words must be in the clip.
- [ ] L3 By hand: press Mic on the controls card twice in a recording, then stop. One clip in the tray, full length.
- [ ] L4 Ended early: no safe way to cause it on purpose. Read the log for `record.endedEarly` after L2 and L3: it
  must not appear.
- [ ] Rollback: if the branch is not merged after the checks, reinstall from `main` with `scripts/install.sh`.
