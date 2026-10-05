# Island Capture, piece 2: the Annotate editor

Date: 2026-10-05. Status: draft for Isaac's review.

## Why

Piece 2 of Island Capture (the CleanShot X replacement; piece 1 shipped to main on 2026-10-05). After a capture,
Isaac marks it up (arrows, boxes, labels, step numbers, hidden details) without leaving Island, and the result goes
back into the tray and onto the clipboard. Only CleanShot's feature ideas are used: every view, icon and asset is
Island's own (SF Symbols are fine).

## What Isaac decided (2026-10-05)

- Scope C: the editor and the markup tools only. The background tool, editable project files and combining images
  are later rounds.
- Image tools A: crop only. Rotate, flip and resize are later.
- Saving A: an edit replaces the tray copy; it is copied to the clipboard again when "Copy to the clipboard" is on.
- Approach A: Island's own editor, with every mark kept as editable data until Done.
- Layout: the mockup's (tools on top, the selected tool's options below, the capture in the middle, size, Copy and
  Done at the bottom). See "Mockup".

## Scope

In: the editor window; arrow (4 styles), rectangle, filled rectangle, ellipse, line, pencil, highlighter, text
(7 styles), counter, spotlight, blur, pixelate; crop; 8 colours plus the macOS colour picker; 3 widths; select, move,
resize, recolour and delete marks; undo and redo; zoom; Copy and Done; opening from the capture card and the tray.

Out: rotate, flip, resize; the background tool; editable project files; combining images; saved colours; the screen
colour picker; opening the editor automatically after every capture.

## The window

- A standard titled, resizable window (minimum 600 by 420 pt), opened at a size that fits the capture in 80% of the
  screen it opens on, centred. One editor per tray item: opening an item that is already open brings its window
  forward.
- Island activates while an editor is key and gives the keyboard back to the previous app when the last one closes.
- **Toolbar** (44 pt): the tools in this order, each an icon button with a tooltip and its key: Arrow (A),
  Rectangle (R), Filled rectangle (F), Ellipse (O), Line (L), Pencil (P), Highlighter (H), Text (T), Counter (N),
  Spotlight (S), Blur (B), Pixelate (X), Crop (C). Undo and redo at the right end. The selected tool is filled with
  the accent colour.
- **Options bar** (36 pt): the tool's name, its styles when it has any (Arrow: 4, Text: 7), the 8 colour swatches
  (red, orange, yellow, green, blue, purple, black, white) and a colour picker button, then the 3 widths (thin,
  medium, thick). Tools without a colour or width hide those controls.
- **Canvas**: the capture on a grey surround with a soft shadow, fitted to the window. ⌘= and ⌘- zoom in and out in
  steps of 25% (25% to 400%), ⌘0 fits again, pinching zooms, and scrolling pans when zoomed in.
- **Bottom bar** (42 pt): the image size in points ("1440 × 900", the cropped size once cropped), Copy, and Done.

## Marks

All geometry is in the capture's points (its pixel size divided by its scale), so widths and text sizes look the
same on a 1x and a 2x capture. Widths: thin 2 pt, medium 4 pt, thick 7 pt. Default colour red, default width medium;
the last colour, width and style used for each tool are remembered for the session.

| Tool | Drawing | Shift while drawing |
|---|---|---|
| Arrow | Drag from tail to head. Styles: straight (line, open head), ringed (filled head, a hollow ring at the tail), curved (a quadratic curve; its bend handle starts 20% of the length off the line, perpendicular, and can be dragged), double (heads at both ends) | Snaps to 45° steps |
| Rectangle | Drag corner to corner; 4 pt rounded corners; stroked | Square |
| Filled rectangle | Same, filled | Square |
| Ellipse | Drag the bounding box; stroked | Circle |
| Line | Drag end to end | Snaps to 45° steps |
| Pencil | Freehand; the points are thinned (a point closer than 1.5 pt to the last kept one is dropped) and smoothed with Chaikin's algorithm (2 passes) when the stroke ends | Straight line from the press point |
| Highlighter | Freehand at 4x the width, 40% opacity, multiply blending, so text underneath stays readable | Straight line from the press point |
| Text | Click to place, type, Return or a click elsewhere ends editing (Shift Return for a new line); an empty text is removed. Size follows the width: thin 14 pt, medium 18 pt, thick 26 pt | n/a |
| Counter | Click to place a filled circle with the next number in white; diameter 24 pt (thin 18, thick 32) | n/a |
| Spotlight | Drag a box; everything outside every spotlight box is dimmed to 55% black | Square |
| Blur | Drag a box; the image inside is blurred (Gaussian, radius 12 pt) | Square |
| Pixelate | Drag a box; the image inside becomes blocks of max(10 pt, shorter side / 12) | Square |
| Crop | Drag a box (or the handles of the current crop); Return or clicking the crop tool again applies it, Escape cancels | Locks the aspect ratio |

Text styles, in this order: Plain (the colour), Bold (the colour, heavy), Outlined (white with a 2 pt outline in the
colour), Pill (white on a rounded box of the colour), Soft pill (the colour on a rounded box of the colour at 15%),
Shadow (white with a dark shadow), Mono (the colour, monospaced).

Counter numbers run 1, 2, 3 in the order the counters were placed; deleting one renumbers the rest so they stay
1 to N.

Blur and pixelate are computed from the original image pixels inside their box only, never from marks drawn above
them, and the saved PNG holds only the blurred or pixelated pixels.

Marks draw in creation order, except that spotlight dimming draws first (directly over the image, under every other
mark) and blur and pixelate draw directly over the image as well.

## Editing

- With the pointer tool active (Escape from any tool, or V), clicking a mark selects it; drawing a new mark selects
  it too. Selected marks show handles: two ends for arrows and lines (plus the bend for a curved arrow), eight for
  boxes, ellipses, spotlights, blurs and pixelates, and none for pencil, highlighter, text and counters (they move
  only).
- Dragging a selected mark moves it; dragging a handle reshapes it; arrow keys nudge it 1 pt (Shift: 10 pt).
- Delete or Backspace removes it. Picking a colour, width or style while a mark is selected changes that mark (and
  becomes the tool's default). Double-clicking a text edits it.
- Hit testing picks the topmost mark within 6 pt of the pointer (the stroke for stroked shapes and lines, the whole
  area for filled shapes, text, counters, spotlights, blurs and pixelates).
- Keys, in order of precedence. While typing text, every key goes to the text, Escape and Return end editing.
  While cropping, Return applies the crop and Escape cancels it. Otherwise Escape first clears the selection, then
  returns to the pointer tool, then closes the window (asking about unsaved changes); Return is Done; the single-letter
  tool keys and V (the pointer tool, which has no toolbar button) choose tools.
- ⌘Z undoes and ⇧⌘Z redoes. Each finished change is one step: a new mark, a move, a reshape, a recolour or restyle, a
  deletion, a text edit, a crop. Up to 200 steps.

## Saving

- **Done** (button, Return, or ⌘S; see the key precedence under "Editing") renders the marks into the image at its full pixel
  size, cropped, writes the PNG over the tray item's file (same item, same name), copies it when "Copy to the
  clipboard" is on, updates the capture card if it is showing that item (thumbnail and size), refreshes the tray
  thumbnail, and closes the window.
- **Copy** (button or ⌘C with nothing selected) copies the rendered image without saving or closing. With a mark
  selected, ⌘C does nothing in this round.
- Closing the window (red button, ⌘W, or Escape as described under "Editing") with unsaved changes asks "Save your
  changes?" with Save, Don't Save and Cancel.
- A copy saved to disk earlier from the card is not changed; Save on the card again writes the new version as a new
  file.

## Opening the editor

- The capture card's fourth button becomes **Edit** (symbol `pencil.tip.crop.circle`, tooltip "Edit") and opens the
  editor for that capture; Preview is no longer used.
- Image items in the tray get an **Edit** action (the same symbol) beside their existing actions.
- Debug: `island://debug?annotate=open` opens the newest capture in the tray; `annotate=sample` opens it with one
  mark of every kind already placed, for checking the rendering; `annotate=close` closes every editor without saving.

## Architecture

### IslandCore (pure, tested)

| Unit | Responsibility |
|---|---|
| `Mark` | One mark: id, kind and geometry (an enum with the data each tool needs), colour (RGBA), width, style |
| `MarkDocument` | The capture's point size, the marks in order, the crop rect; adding, replacing, removing, reordering; counter renumbering; the rendered size |
| `MarkHistory` | Undo and redo of `MarkDocument` snapshots, up to 200 |
| `MarkGeometry` | Hit testing, handles and reshaping, moving and nudging, 45° and square snapping, the curved arrow's default bend, pencil thinning and Chaikin smoothing, pixelate block size, crop clamping and aspect lock |
| `MarkStyle` | Widths, text sizes and counter sizes per width; the 7 text styles; the 4 arrow styles; the 8 colours |

### Island app

| Unit | Responsibility |
|---|---|
| `AnnotateWindowController` | The window, its size, focus hand-off, close with unsaved changes, one per tray item |
| `AnnotateCanvasView` | An `NSView` that draws the image and the marks through `MarkRenderer`, takes the mouse and keyboard for the active tool, shows selection handles and the text field while typing |
| `MarkRenderer` | Core Graphics drawing of every mark, used both on screen and for the saved PNG; Core Image for blur and pixelate |
| `AnnotateToolbar` | The SwiftUI toolbar, options bar and bottom bar |
| `AnnotateFeature` | Opens editors for tray items, saves into the tray, updates the card, copies |

## Errors and edge cases

- The tray item's file is missing: the editor does not open; an island peek says "Could not open the capture".
- Writing the PNG fails: the window stays open with an alert "Could not save the capture", and nothing is lost.
- The tray item is deleted while its editor is open: Done offers to save it as a new tray item instead.
- A crop smaller than 8 by 8 pt is not applied.
- A capture with an alpha channel (a window capture) keeps its transparency in the saved PNG.

## Testing and verification

- IslandCore tests first for every unit in the IslandCore table: each tool's geometry and hit testing, handles and
  reshape, snapping, pencil smoothing, counter renumbering, crop clamping, undo and redo limits, style tables.
- On screen through the debug routes: `annotate=sample` renders every mark kind, cropped and uncropped, at 1x and 2x;
  crops of the editor window are compared with the mockup; Done is checked by reading the tray PNG's size and
  pixels at a known mark position; Copy is checked with `clipboard info`.
- Isaac's hands-on pass: drawing each tool, editing text, moving and resizing marks, undo, crop, Done and Copy.

## Mockup

![The editor window](2026-10-05-annotate-editor.png)
