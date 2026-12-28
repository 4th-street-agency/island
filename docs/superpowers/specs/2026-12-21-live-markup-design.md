# Live markup while recording

Isaac, 2026-12-21: "can you add a live markup tool when I'm doing a screen recording? I want to be able to do live
annotation. Maybe add a keyboard shortcut that triggers an annotation menu during recording that I can select from,
use apple pencil 'squeeze' menu as inspo", then "go with ... fading marks". Design approved 2026-12-21. The ring menu
and the Option+D shortcut were proposed on 2026-12-21 and not objected to; they are Claude's calls, easy to change.

## Intent

While recording a walkthrough, Isaac wants to point at things: circle a button, draw an arrow, light up one area,
and have those marks appear in the video, then get out of the way.

## Goals

- While Island is recording, a shortcut (default **Option+D**, changeable in Settings > Capture next to the other
  capture shortcuts) opens a **tool ring at the pointer**, in the spirit of the Apple Pencil squeeze palette: a small
  circle of round buttons around the pointer.
- Ring contents: Pen, Highlighter, Arrow, Rectangle, Ellipse, Spotlight; four colours (red, yellow, green, blue from
  `MarkColor.palette`); Keep (on or off); Clear.
- Choosing: click a button, or press its key, with the ring open or while drawing (Isaac
  2026-12-28). Tool keys match the screenshot editor (P, H, A, R, O, S); colours 1 to 4; K keep; C clear. Esc or the
  shortcut again closes the ring without choosing.
- A key's choice while drawing shows a label beside the pointer for a second, never recorded (Isaac 2026-12-28).
- After a tool is chosen, the pointer draws on the recorded display. Clicks do not reach apps while drawing. Esc, or
  the shortcut then Esc, ends drawing and clicks go through again. The pointer shows a crosshair while drawing.
- **Marks fade by default:** a mark stays fully visible for 3 s after it is finished, then fades out over 0.6 s.
  With Keep on, marks stay until Clear or until the recording stops. Keep is remembered for the next recording.
- Marks are in the video, and so is the pointer, as a crosshair while drawing. The ring and the label are not. (Hiding
  the pointer means changing the stream's configuration, which ends the file on macOS 27.3, measured 2026-12-28.)
- The last tool, colour and Keep are remembered (as the screenshot editor remembers its tool).
- Shapes use the editor's look (`MarkRenderer.drawMark`), width medium.
- The shortcut is only registered while recording, so Option+D types ∂ as usual otherwise.

## Non-goals

- Text, counters, blur, pixelate and crop (they need typing or editing a frame; later if wanted).
- Moving or editing a mark after drawing it. Undo is one key: ⌘Z removes the newest mark.
- Markup outside a recording (presenting without recording). Possible later on the same overlay.
- Drawing on a display that is not being recorded.

## Anti-goals

- Never leave Isaac stuck in drawing mode: Esc always ends it, the recording stopping always ends it, and the menu bar
  stop control ends it.
- Never put the ring or other chrome into the video.

## Facts from the code (2026-12-21)

- `ScreenRecorder` excludes Island as an application and re-includes only windows whose identifier is
  `ScreenRecorder.includedWindowIdentifier` (the face bubble). `refreshFilter()` re-reads windows after one appears.
  A marks window with that identifier is recorded; the ring window, without it, is not.
- `RecordingFlow.isRecording` and `start(display:rect:)` give the recorded display and area.
- `HotkeyCenter` registers Carbon hotkeys (no permission needed) for `CaptureAction` cases; capture defaults are
  Option+Shift with a number key. Option+D is unused.
- `MarkTool`, `MarkColor`, `MarkWidth`, `Mark` and `MarkRenderer.drawMark(_:in:)` exist for the screenshot editor.

## Approaches

1. **Two windows over the recorded display (chosen).** A marks window (borderless, transparent, above normal
   windows, ignores the mouse except while drawing, tagged for recording) and a separate ring window (not tagged, so
   not recorded). Reuses the editor's marks and renderer.
2. One window that holds both. Rejected: the ring would be recorded, or the filter would need per-layer tricks.
3. Draw into the video frames directly. Rejected: `SCRecordingOutput` writes the file itself; compositing would mean
   replacing the recording pipeline.

## Design

- `CaptureAction.markup` (title "Live markup", tour text "Draw on the screen while recording"), default Option+D.
  Registered with the others but only active while recording; pressed while not recording it does nothing.
- `LiveMarkupController` (Island): owns the marks window and the ring window for the recorded display. Created at
  recording start, closed at stop. After the marks window first shows, `refreshFilter()` so it is in the stream.
- `LiveMarks` (IslandCore, pure and tested): the list of marks with their finish times, Keep, `visible(at:)` returning
  each mark with its opacity (1 until 3 s, linear to 0 at 3.6 s, removed after), `clear()`, `undo()`. Drawing a
  mark in progress is always opacity 1.
- `MarkupRing` (IslandCore, pure and tested): button layout around a centre point, kept inside the display's visible
  frame (the ring shifts inward near an edge), key to choice mapping.
- The marks view redraws on a display link only while any mark is fading; idle otherwise.
- Spotlight: the editor's spotlight, a dim layer (black at 0.55, `MarkGeometry.spotlightDim`) over the display with
  the dragged rectangle left clear; it fades like other marks.
- Settings > Capture: the new shortcut row. No other settings.

## Edge cases the plan must cover

- Area recording: marks outside the recorded area are simply not in the video; drawing is not limited.
- The recording stops (any way) while the ring is open or while drawing: both windows close, drawing ends.
- Multiple displays: the ring and drawing are on the recorded display only; the shortcut with the pointer on another
  display opens the ring at the nearest point of the recorded display.
- Spaces and full-screen apps: windows join all spaces and show over full-screen apps.
- The shortcut pressed while drawing: reopens the ring at the pointer (to switch tool) without ending drawing.

## Left to the builder

Ring radius and button size (start from 44 pt buttons on a 70 pt radius), the ring's open and close animation within
the existing Motion tokens, the crosshair cursor choice.
