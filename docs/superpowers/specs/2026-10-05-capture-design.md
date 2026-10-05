# Island Capture, piece 1: capture and the island card

Date: 2026-10-05. Status: draft for Isaac's review.

## Why

Isaac wants CleanShot X's feature set inside Island, tied into the tray and clipboard Island already has, so he no
longer needs CleanShot. The full feature map was agreed on 2026-10-05 and split into six pieces, each with its own
spec, plan and build:

1. **Capture and the island card (this spec)**
2. Annotate editor, with the background tool
3. Quick wins: text recognition (OCR), QR codes
4. Screen recording (MP4, GIF, audio, click and keystroke overlays, camera bubble)
5. Scrolling capture
6. Video editor (optional, decided after piece 4)

CleanShot Cloud is out of scope. Only CleanShot's feature ideas are used: every view, icon and asset is Island's own,
and nothing from CleanShot's app or site ships or is copied into the repo.

## What Isaac said (2026-10-05)

- Start with capture; use ⌥⇧ shortcuts, not ⌘⇧.
- Every capture copies to the clipboard by default.
- The island replaces CleanShot's Quick Access Overlay; the tray is the capture history.
- Pin stays in piece 1.

## Scope

In: area, window and fullscreen capture; self-timer; freeze screen; crosshair and magnifier; retake last area; four
global shortcuts and a capture menu; the capture card in the island with Copy, Save, Pin, Open, Delete and drag-out;
pinned (floating) captures; every capture into the tray and onto the clipboard; the Screen Recording permission in
onboarding; a Capture page in Settings; debug routes for verification.

Out (later pieces): annotation, backgrounds, OCR and QR, recording, scrolling capture, video editing, cloud sharing,
file formats other than PNG, a 1x export option.

## User-facing behaviour

### Shortcuts

| Shortcut | Action |
|---|---|
| ⌥⇧3 | Fullscreen: the display under the pointer |
| ⌥⇧4 | Area. Press Space before dragging to switch to Window mode |
| ⌥⇧5 | Capture menu, dropping down from the island: Area, Window, Fullscreen, Timer (3, 5, 10 s), Retake last area |
| ⌥⇧6 | Retake last area at once |

Registered with Carbon `RegisterEventHotKey`, which needs no permission. Each binding can be changed or turned off on
the Capture settings page. A binding another app already holds fails to register; the Capture page shows "In use by
another app" on that row and the other shortcuts keep working.

### Selecting an area

- One borderless overlay window per display, above everything (`.screenSaver` level), joining all Spaces, appearing
  under the pointer's display first and on the others at once.
- The screen dims to 35% black outside the selection; the selection shows the real screen at full brightness.
- Crosshair lines run across the whole display through the pointer while nothing is selected.
- The magnifier follows the pointer (offset so it never covers the point being chosen): a 9x zoom of 15 by 15 points
  in a circle 120 pt across, the centre pixel outlined, and below it the pointer's position in points.
- While dragging, a size label sits under the selection: "1440 × 900" in points.
- Keys while selecting: Shift locks the aspect ratio of the selection as it is when Shift goes down; holding Space
  moves the selection instead of resizing it; arrow keys nudge the selection by 1 pt (Shift + arrow: 10 pt); Return
  captures the current selection; Escape cancels; Space before any drag switches to Window mode.
- A selection may not cross from one display to another; it clamps to the display it started on.
- Releasing the mouse captures. A drag under 4 pt in both directions counts as a click: in Area mode it captures
  nothing and keeps the overlay open.

### Window mode

- The window under the pointer is highlighted with a tinted fill and its frame outlined; clicking captures it.
- Windows come from `SCShareableContent` (on-screen, normal layer, not Island's own, not the desktop).
- The capture is the window alone (`SCContentFilter(desktopIndependentWindow:)`), with its shadow when "Window
  shadow" is on (default on), on a transparent background.

### Freeze screen

Setting, default off. When on, all displays are captured the moment the overlay opens and the overlay shows that still
image; the capture is cropped from it, so menus and hover states can be captured. When off, the overlay is live and the
capture is taken after the overlay is hidden (one display refresh later). The magnifier always reads from a still taken
when the overlay opened, refreshed every 0.5 s while the overlay is open in live mode.

### What a capture leaves out

- Island's own windows, always (the island, its child circle, the overlay, pinned captures).
- Desktop icons when "Hide desktop icons" is on (default off): Finder's desktop windows are excluded from the filter.
- The pointer, always.

### Self-timer

Picking Timer in the capture menu then a length starts a countdown in the island ("Capture in 3", amber, like the
break countdown) and then takes a Fullscreen capture of the display under the pointer at that moment. Clicking the
countdown or pressing ⌥⇧5 cancels it. (Island never takes the keyboard, so Escape is not used here.)

### The capture card

- After a capture, the island opens a card for 6 s (setting: 3, 6, 10 s, or "Until I close it").
- The card shows the thumbnail on the left (aspect fit in 150 by 96 pt, 10 pt corners), and on the right a title
  ("Area", "Window: Safari", "Fullscreen"), a detail line ("1440 × 900 · Copied"), and five actions: Copy, Save, Pin,
  Open, Delete.
- The pointer over the card keeps it open; leaving it restarts the timer at 2 s. A click outside the island, or the
  close button shown on hover, closes it.
- Dragging the thumbnail drags the PNG file out to any app; a drag that ends in another app closes the card.
- Copy puts the image on the clipboard again (and the detail line says "Copied"). Save writes the PNG to the save
  folder (default: the macOS screenshot location) and the detail line says "Saved"; clicking Save again reveals it in
  Finder. Pin opens it as a floating window. Open opens the file in Preview (until piece 2's editor replaces it). Delete
  removes it from the tray and closes the card; it does not touch a copy already saved to disk or the clipboard history
  entry.
- A new capture while the card is open replaces it.
- In notch style the card sits below the notch band like the expanded panel; floating, it is a 360 by 124 pt card.

### Pinned captures

- A borderless floating window at the capture's size in points (capped at 60% of the display, scaled down to fit),
  12 pt corners, a soft shadow, above normal windows on all Spaces.
- Drag anywhere to move; arrow keys move it 1 pt (Shift: 10 pt) while it is key; scroll or pinch resizes it; ⌘0
  returns to 100%; a right-click menu has Copy, Save, Opacity (100, 75, 50, 25%), Lock and Close.
- Lock makes it ignore the mouse (clicks go to the app underneath) until unlocked from the capture menu ("Unlock pinned
  captures") or the Capture settings page.
- Escape (while it is key) or the close button that appears on hover closes it. Pins do not survive a relaunch.

### Tray and clipboard

- Every capture is written into the tray as Island's own copy ("Island Capture <date> at <time>.png"), so the tray is
  the capture history and keeps its existing 60 item limit.
- With "Copy after capture" on (default on), the PNG goes on the general pasteboard. Island writes it as an ordinary
  copy, not through `ClipboardFeature`'s own-write path, so clipboard history records it like any other image copy.
- Saved files are named "Island Screenshot 2026-10-05 at 14.03.22.png" (locale-independent 24 hour time). They start
  with "Island", so `ScreenshotFiles.isScreenshot` (prefix "Screenshot ") never adds them to the tray a second time.

### Permission

- New onboarding step and `OnboardingPermission.screenRecording`, checked with `CGPreflightScreenCaptureAccess()` and
  requested with `CGRequestScreenCaptureAccess()`, with a button to the Screen Recording pane in Privacy & Security.
- Without the permission, a shortcut shows an island peek "Allow Screen Recording" that opens the same pane; nothing
  else happens.
- macOS asks about once a month whether Island may keep recording the screen; the spec accepts that.

### Settings: a Capture page

Placed after "Tray and clipboard". Rows: the four shortcuts (record a new one, or turn it off), Freeze screen, Window
shadow, Hide desktop icons, Copy after capture, Show the capture card for (3, 6, 10 s, Until I close it), Save folder
(choose, default "Same as macOS screenshots"), Unlock pinned captures, and the permission status with a Grant button.

## Architecture

### IslandCore (pure, tested)

| Unit | Responsibility |
|---|---|
| `CaptureGeometry` | Display frames in AppKit and CoreGraphics (top-left) coordinates, points to pixels for a display's scale, clamping a rect to a display, the magnifier's source rect, nudging |
| `CaptureSelection` | The drag state: start point, current rect, aspect lock, move mode, click versus drag (4 pt), Return and Escape outcomes |
| `CaptureMode` and `CaptureRequest` | Area, window, fullscreen, retake; timer length; which display |
| `CaptureNaming` | Tray and save file names from a date |
| `CaptureCardPolicy` | When the card opens, holds, closes and is replaced (auto-close length, hover hold, 2 s after leaving) |
| `CaptureShortcuts` | The default bindings, key code and modifier encoding for prefs, display strings ("⌥⇧4") |
| `PrefKey` additions | `capture.shortcut.fullscreen`, `.area`, `.menu`, `.retake`, `capture.freeze`, `capture.windowShadow`, `capture.hideDesktopIcons`, `capture.copy`, `capture.cardSeconds`, `capture.saveFolder`, `capture.lastArea` |
| `ActivityKind.capture`, `PanelTab` unchanged | The card is an island state, not a tab |
| `IslandShapeKind.captureCard` | Size and corners in both styles (`IslandMetrics`) |
| `SettingsPage.capture` | Title "Capture", symbol `camera.viewfinder`, placement of the new keys |

### Island app

| Unit | Responsibility |
|---|---|
| `HotkeyCenter` | Registers and unregisters Carbon hot keys from `CaptureShortcuts`; reports which failed |
| `CaptureEngine` | ScreenCaptureKit: `SCShareableContent` for displays and windows, `SCScreenshotManager.captureImage` with filters that exclude Island and optionally the desktop; returns a `CGImage` plus its point size and scale |
| `SelectionOverlayController` | One overlay window per display, the dim, crosshair, magnifier and size label views, key handling, window highlighting; produces a `CaptureRequest` or a cancel |
| `CaptureFeature` | `IslandFeature` that ties it together: shortcut to overlay to engine to tray, clipboard and card; the timer countdown activity; the last area; prefs sync; debug routes |
| `CaptureCardView` | The card in the island, its actions and drag-out |
| `PinnedCaptureWindow` | Floating window, its gestures, menu and lock |
| `CaptureSettings` | The Capture settings page and its live preview |

### Data flow

Shortcut or menu, then `CaptureFeature` checks permission, then the overlay (or straight to the engine for fullscreen
and retake), then `CaptureEngine` returns the image, then PNG data is written into the tray, then the clipboard if
"Copy after capture" is on, then the island shows the card. Save, Pin, Open and Delete act on the tray item's file.

## Errors and edge cases

- No permission: the "Allow Screen Recording" peek; no overlay.
- A display connects, disconnects or changes resolution while the overlay is open: the overlay closes and the capture
  is cancelled with a peek "Display changed".
- `SCScreenshotManager` throws: a peek "Capture failed" and nothing is written.
- Retake with no last area, or a last area no longer on any display: falls back to Area mode.
- Full screen apps: the overlay joins the full screen Space.
- A capture while a break screen is up: shortcuts are ignored during a break.

## Testing and verification

- IslandCore tests first for every unit in the IslandCore table: coordinate conversion on a 2x display and a 1x display
  side by side, clamping, aspect lock, move mode, click versus drag, nudging, file names, card policy timings, shortcut
  encoding, settings placement.
- Debug routes: `island://debug?capture=fullscreen`, `capture=rect&x=..&y=..&w=..&h=..` (captures a fixed rect without
  the overlay), `capture=card` (shows the card for the newest tray capture), `capture=overlay` then `capture=close`.
- On screen: capture a fixed rect through the debug route, compare its pixel size with the rect times the scale, check
  the tray item and the clipboard history entry, and screenshot the card in floating style. The overlay, magnifier and
  window highlight are checked from screenshots taken while it is open.
- Not testable automatically: a person dragging a selection. Isaac does one real pass per release.

## Risks

- The monthly Screen Recording reconfirmation prompt.
- `RegisterEventHotKey` cannot take ⌘⇧3/4/5 from macOS; Isaac chose ⌥⇧, which macOS does not use by default.
- Overlay windows above full screen apps on every Space need care with collection behaviour; the plan's first task
  proves it on Isaac's Studio Display before the rest is built.

## Mockup

![The capture card, floating style](2026-10-05-capture-card.png)
