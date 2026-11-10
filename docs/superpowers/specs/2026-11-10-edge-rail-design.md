# Edge rail: design spec

Date: 2026-11-10. Branch: `feat/edge-rail`. Asked by Isaac: "add an option for island to be mounted to the left or right side of the mac screen. It could become a separate tool bar that I can activate on hover to press. The visual interface I'm imagining is similar to Apple's camera control interface on iPhone."

Prototype: `docs/prototypes/edge-rail.html` (clickable, for the look and the hover feel; no Swift yet).

## Why

Isaac's new MacBook Pro (Mac17,10, M5 Max, macOS 27.2) has a native Dynamic Island. Island hugs the camera cutout the way it hugs a notch, so the two draw on top of each other: in his photo of 2026-11-10 the native island shows Now Playing around Island's own Now Playing pill.

Island cannot hand its activities to the native island or work around it (measured 2026-11-10):

- `Activity.request` and every other way to start a Live Activity is `@available(macOS, unavailable)` in the macOS 27.2 SDK, and so is WidgetKit's `DynamicIsland`.
- `MenuBarAgent` draws the native island from Live Activity scenes it hosts for system clients (the one seen that day came from `com.apple.Sharing.AirDropUI`). The only third party path is Live Activities from a paired iPhone.
- The native island is not in the window list, did not appear in Island's own screen recording, and showed no frame through Accessibility.
- The camera cutout is 59 pt wide (`auxiliaryTopLeftArea` ends at 838.5 pt, `auxiliaryTopRightArea` starts at 897.5 pt on a 1736 pt wide screen).

So on this display Island moves out of the native island's way, to the right edge of the screen, as a rail you open by hovering.

## Goals

- A placement for each display in Settings, General: **Top** (today's island, notch or floating) or **Right edge** (the rail). A Mac whose built-in display has a native Dynamic Island starts with Right edge on that display; every other display starts with Top, so the Studio Display keeps its island.
- At rest the rail is a handle on the right edge, always shown (Isaac 2026-11-10), with live indicators beside it.
- Hovering the handle opens the rail: one icon per tool, the one under the pointer named in yellow beside it, in the manner of iPhone Camera Control.
- Scrolling on the open rail moves the selection one tool per step, with a haptic tick on a Force Touch trackpad.
- Clicking a tool opens its card beside the rail, built from the panel pages Island already has, so every feature works from day one.
- A tool with a level adjusts it with a Camera Control style ruler in its card, by scrolling: the timer's length in the Timer card, the volume in the Now Playing card.
- Notices slide out sideways from the handle and tuck back in. Volume and brightness show as a vertical level on the edge.
- Dragging files to the handle opens the rail as the Tray's drop target.

## Non-goals

- The left edge. The setting is shaped for it (`Placement.edge(.left)`), but only Right edge ships in this round (Isaac chose right).
- Talking to the native island in any way, or covering it.
- A rail and a top island on the same display at once.
- New features. The rail is a new way into the tools Island already has.

## How it works

### Placement

`IslandPlacement` (IslandCore): `.top` or `.edge(.right)`, stored per display as `island.placement.<display UUID>` with a default from `IslandPlacement.default(hasNativeIsland:)`. A display has a native island when it is built in and its camera gap (`frame.width - auxiliaryTopLeftArea.width - auxiliaryTopRightArea.width`) is under 100 pt; a classic notch is about 180 pt wide. `IslandWindowManager` already keeps one window controller per island display; a display placed at the right edge gets an `EdgeRailWindowController` instead of an `IslandWindowController`.

### Geometry

`EdgeRailMetrics` (IslandCore, tested), all in points, from the display's visible frame:

| Part | Size | Place |
|---|---|---|
| Handle | 5 x 56, fully rounded | flush with the right edge, centered on `anchorY` |
| Hot zone | 6 x 120 | the screen's last 6 points, the handle's height plus 32 above and below |
| Rail | 44 wide, 40 per tool plus 12 top and bottom | 8 in from the edge, centered on `anchorY`, clamped inside the visible frame |
| Label | text, 11 pt semibold, tracked 1.2, uppercase, #FFD60A | 10 left of the rail, centered on the selected tool |
| Card | 300 x up to 420 | 12 left of the rail, top aligned with the selected tool, clamped inside the visible frame |
| Indicators | 14 pt circle or chip | 6 left of the handle |

`anchorY` defaults to the middle of the visible frame and is stored per display after the handle is dragged vertically (`island.edgeAnchor.<display UUID>`, a 0 to 1 fraction).

The window is one borderless, non activating panel at the status bar level, 360 pt wide and the visible frame's height, flush with the right edge. It is click through everywhere except the handle, the rail, the label and the card, through the `hitTest` the window manager already supports.

### States

`EdgeRailState` (IslandCore, tested), driven by the same `IslandInput`s the top island uses plus `scroll(steps)`:

1. **Rest.** Handle and indicators only.
2. **Open.** The pointer has stayed in the hot zone for the hover delay (the `hoverDelay` setting, 0.15 s by default on the rail). The rail slides in from the edge with `IslandMotion.hoverIn` (stiffness 250, damping 14). The tool under the pointer is selected and its label shows.
3. **Card.** A click on a tool, or a scroll step while its card is open, shows that tool's card with `IslandMotion.expand` (200, 22). Clicking another tool swaps the card's content with `contentIn` and `contentOut`.
4. Leaving the rail, label and card for 0.3 s, Escape, or a click elsewhere closes everything with `IslandMotion.collapse` (250, 28).

Selection: on the open rail the pointer's tool is selected. Scrolling moves the selection one tool per 24 points of scroll delta (one notch of a wheel), stops at the ends without wrapping, and plays `NSHapticFeedbackManager.defaultPerformer.perform(.alignment, ...)` per step. While a card with a level is open, scrolling adjusts the level instead (see Rulers).

Tools, top to bottom, each with the symbol the panel header uses today: Now Playing (`music.note`), Timer (`timer`), Breaks (`cup.and.heat.waves.fill`), Calendar (`calendar`), Agents (`sparkles`), Tray (`tray.full`), Clipboard (`doc.on.clipboard`), Capture (`camera.viewfinder`). Tools whose feature is switched off in General, Features are left out.

### Cards

A card is the existing panel page for that tool (`PanelTab` pages, Capture's tools and the Timer and Breaks pages), hosted in a black card with the island's corner radius, at 300 pt wide instead of the panel's width. Pages that lay out in two columns today get a one column layout when narrower than 340 pt. No page is rewritten for the rail.

### Rulers

The Timer card's length and the Now Playing card's volume get a ruler: a horizontal strip of ticks under a fixed yellow needle, the value large above it. One scroll step moves one tick (1 minute, or 1/16 of the volume, 1/64 with Option and Shift as the keys do today). The value applies as it changes, with the same haptic tick. Brightness has no tool, so it keeps its keys and the vertical level below.

### Live activities

The arbiter is unchanged; only the drawing differs.

- **Indicators at rest:** the primary activity's compact form becomes an indicator left of the handle: the break ring (with its minutes when under 10), the timer's ring, a three bar waveform while music plays, a dot for an agent waiting. The child circle's activity, if any, stacks below it.
- **Notices:** a peek slides out of the handle as a pill (the existing compact view, laid out horizontally), holds for its time and tucks back in with `peekOpen` and `peekClose`.
- **Volume and brightness:** a vertical level, 8 x 140, 10 pt in from the edge at the handle's height, with the percent above it, for 1.5 s.
- **Drop zone:** a file drag reaching the hot zone opens the rail with the Tray tool selected and its card as the drop target.

### Displays, full screen and Spaces

Everything the top island does for these carries over: one window per placed display, hidden on a display whose current Space is a full screen app's when "Hide in full screen apps" is on, on all Spaces, and moved when the display's frame changes.

## Testing

IslandCore, Swift Testing:

- `IslandPlacement.default`: built in display with a 59 pt gap gives Right edge; a 180 pt notch, an external display and a display with no gap give Top.
- `EdgeRailMetrics`: every frame in the table for the MacBook's 1736 x 1133 screen and the Studio Display's 2560 x 1440; clamping at the top and bottom of the visible frame; the anchor fraction round trip.
- `EdgeRailState`: rest to open only after the delay; scroll stops at both ends; a scroll with a level card open changes the level and not the selection; leaving for 0.3 s closes; Escape closes.
- Rulers: step sizes and clamping, the volume ruler sharing `MediaKeyStep` with the volume keys.

By hand on the MacBook Pro: no overlap with the native island; the rail never opens while scrolling a web page at the right edge or dragging a window's right border; the handle survives a display change and a Space change; full screen hides it.

## Risks

- **Accidental opening.** Browsers and editors put scrollbars at the right edge. The hot zone covers only the handle's height plus 32 pt and needs the hover delay, and a drag in progress never opens the rail.
- **Window tiling.** macOS tiles windows dragged to the screen edge when "Drag windows to screen edges to tile" is on (it is off on Isaac's Mac). The rail ignores a window drag, so tiling still works.
- **Panel pages at 300 pt.** Some pages were laid out for the panel's width and need a one column fallback.
- **Native island changes.** If Apple opens the island to third parties later, Top placement can be revisited; the rail stays as an option.

## Build order

1. This spec and the prototype, for Isaac's sign off.
2. Placement setting, `EdgeRailMetrics`, the window on the right edge, rest and open states, tool icons and labels, cards from the existing pages. Fixes the clash.
3. Indicators, sideways notices, the vertical volume and brightness level, full screen.
4. Scroll selection and haptics, rulers, the drop zone, dragging the handle, Settings and the welcome tour's copy, a DMG.
