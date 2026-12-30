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
- At rest the rail is a handle on the right edge, always shown (Isaac 2026-11-10).
- Hovering the handle opens the rail: one icon per tool, the one under the pointer named in yellow beside it, in the manner of iPhone Camera Control.
- Scrolling on the open rail moves the selection one tool per step, with a haptic tick on a Force Touch trackpad.
- Clicking a tool opens its card beside the rail, built from the panel pages Island already has, so every feature works from day one.
- A tool with a level adjusts it with a Camera Control style ruler in its card, by scrolling: the timer's length in the Timer card, the volume in the Now Playing card.
- Nothing pops out into the screen (Isaac 2026-11-10). Only the rail's label and an open card reach into the screen. Notices and live indicators are not drawn on the edge: they live in the menu bar (Isaac 2026-11-11, see "Live activities in the menu bar").
- Anything the native Dynamic Island already shows is left to it (Isaac 2026-11-10): volume and brightness, Focus changes, Bluetooth and AirPods connections, charging and low battery, and the Now Playing indicator. See "Left to the native island".
- Dragging files to the handle opens the rail as the Tray's drop target.

## Non-goals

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
| Handle | 5 x 56, its left end fully rounded, its top and bottom ends sloping into the screen edge on concave curves of radius 8 like the notch's bezel flare (Isaac 2026-11-10) | flush with the right edge, centered on `anchorY` |
| Hot zone | 6 x 120 | the screen's last 6 points, the handle's height plus 32 above and below |
| Rail | 44 wide, 40 per tool plus 12 top and bottom | 8 in from the edge, centered on `anchorY`, clamped inside the visible frame |
| Label | text, 11 pt semibold, tracked 1.2, uppercase, #FFD60A, on a faint backing (black at 42%, radius 6, padding 3 by 8; Isaac 2026-11-10) | 10 left of the rail, centered on the selected tool |
| Card | 300 x up to 420 | 12 left of the rail, top aligned with the selected tool, clamped inside the visible frame |
| Edge chips | removed (Isaac 2026-11-11): live activities moved to the menu bar. `EdgeRailMetrics.chipFrames` and the chip statics are gone | none |

`anchorY` defaults to the middle of the visible frame and is stored per display when the tab is dropped (`island.edgeAnchors`, see "Moving the rail"). A non-finite anchor is the middle (stress test of main, 2026-11-11).

The window is one borderless, non activating panel at the island's level, 380 pt wide (the card's 300 plus its 12 gap, the rail's 44 and its 8 inset make 364, and the rest leaves room for the card's shadow) and the visible frame's height, flush with the screen's own right edge (the screen frame, not the visible frame, so a Dock kept on that side never pushes the rail off the edge; stress test of main, 2026-11-11). It is click through everywhere except the handle, the rail, the label and the card, through the `hitTest` the window manager already supports.

### States

`EdgeRailState` (IslandCore, tested), driven by the same `IslandInput`s the top island uses plus `scroll(steps)`:

1. **Rest.** The handle only.
2. **Open.** The pointer has stayed in the hot zone for 0.15 s (`EdgeRailMetrics.hoverDelay`, its own value: the island's `hoverDelay` setting stays the island's) with no mouse button down, so a drag never opens it. The rail slides in from the edge with `IslandMotion.hoverIn` (stiffness 250, damping 14). The tool under the pointer is selected and its label shows.
3. **Card.** A click on a tool, or a scroll step while its card is open, shows that tool's card with `IslandMotion.expand` (200, 22). Clicking another tool swaps the card's content with `contentIn` and `contentOut`.
4. Leaving the rail, label and card for 0.3 s, Escape, or a click elsewhere closes everything with `IslandMotion.collapse` (250, 28).

The label (Isaac 2026-11-10) slides out from its icon toward the screen and scales in on `hoverIn`, glides between tools on `peekOpen` with its width following the name and the names cross-fading, and slides back into the rail on `collapse`; with Reduce Motion it only fades.

Selection: on the open rail the pointer's tool is selected. Scrolling moves the selection one tool per 24 points of scroll delta (one notch of a wheel), stops at the ends without wrapping, and plays `NSHapticFeedbackManager.defaultPerformer.perform(.alignment, ...)` per step. While a card with a level is open, scrolling adjusts the level instead (see Rulers).

Tools, top to bottom, each with the symbol the panel header uses today: Now Playing (`music.note`), Timer (`timer`), Breaks (`cup.and.heat.waves.fill`), Calendar (`calendar`), Agents (`sparkles`), Tray (`tray.full`), Clipboard (`doc.on.clipboard`), Capture (`camera.viewfinder`), Settings (`gearshape`). Tools whose feature is switched off in General, Features are left out. Settings is always there and opens the Settings window, as the panel header's gear does, so a Mac with only the rail and no menu bar icon can reach Settings (controller ruling, final review 2026-11-10).

### Cards

A card is the existing panel page for that tool (`PanelTab` pages, Capture's tools and the Timer and Breaks pages), hosted in a black card with the island's corner radius, at 300 pt wide instead of the panel's width. Pages that lay out in two columns today get a one column layout when narrower than 340 pt. No page is rewritten for the rail.

### Rulers

The Timer card's length and the Now Playing card's volume get a ruler: a horizontal strip of ticks under a fixed yellow needle, the value large above it. One scroll step moves one tick (1 minute, or 1/16 of the volume, 1/64 with Option and Shift as the keys do today). The value applies as it changes, with the same haptic tick. Setting the volume this way shows no macOS overlay (measured 2026-11-06: only a key press does), so the card's own number is the feedback.

### Drop zone

A file drag reaching the hot zone opens the rail with the Tray tool selected and its card as the drop target.

### Live activities in the menu bar

Isaac 2026-11-11: the edge chips (live activities and notices as pills above and below the tab) are removed; the rail is the tab and its tools again. Live activities show as menu bar items instead, built by the menu bar activities plan (`docs/superpowers/plans/2026-11-11-menu-bar-activities.md`). The arbiter, `ActivityArbiter.ranked` and `EdgeChips.make` stay as the source those items read: `EdgeChips.menuBar` gives one item per activity (`MenuBarActivitiesController`), drawn plain: a symbol or ring and a short value, no capsule. The menu bar blends status item content, so a black fill does not show; Isaac kept the plain look (2026-11-12). The items follow the menu bar's light or dark look like the other items (Isaac 2026-12-30, after the white break countdown all but vanished on a light bar): the value, an untinted ring or symbol, and a white tint take the bar's label colour, and any other tint goes through `MenuBarInk`, kept where it reads at 3:1 against a bar a little darker than the measured light bar (#E0E0E0 for #EDEAEA) and deepened on a light bar where it does not. `Island --render-menubar <folder>` draws sample items on both bars; before and after renders are in `2026-12-30-menu-bar-contrast/`.

- **When.** The items show only while some display has a rail and Island is not hidden (Hide Island removes them).
- **At most 3.** Left to right: the ongoing activities, lowest ranked on the left (one per kind); then the waiting agents that are not the primary (`.agentWaiting`, neither ongoing nor a notice, so a peek no longer pushes one out); then the primary notice or waiting one, rightmost. Over 3, the lowest ranked ongoing ones go first, then the lowest waiting agents; the primary is never dropped.
- **Urgent rightmost** (final review 2026-11-11, Isaac's ruling). When the menu bar runs out of room, for example when a menu heavy app's menus reach past the camera housing, macOS hides the leftmost status items first. On a display with only the rail the menu bar is the one place a waiting agent or a notice shows, so the most urgent item sits nearest the system items and is the last to go. The cost: a new urgent item lands on the right, which `MenuBarPlan` handles by building the row again; an item leaving is still only removed, and a lower ranked ongoing one arriving on the left is still only added in front.
- **Clicks** (final review 2026-11-11). A click does what a click on the island does for that activity (`AppModel.activateActivity`, shared with the island): an agent waiting switches to its app, the capture countdown is cancelled, the recording shows its controls (its countdown is cancelled), and the "Allow Screen Recording" peek opens Privacy. Anything else opens the item's card by the path the "Open Island" menu item takes (`MenuBarClick`, through `PanelRoute`): the rail under the pointer, else the top island on that display, else the first rail. A click on the Studio Display's menu bar therefore opens that display's panel, not the MacBook rail. A second click on an item whose card is already open closes it. An item with no card (a plain notice) does nothing more.
- **VoiceOver.** Each item's label is the activity's own ("Timer, 4:59") and its help says what a click does: "Switches to <app>" for an agent, "Opens the <Tool> card" for the others, or the cancel, controls and Privacy wording above.

### Left to the native island

While a display with a native Dynamic Island is connected and awake, Island leaves to macOS everything that island shows (Isaac 2026-11-10: "this variant of the bar should drop any activities that conflict with what the native dynamic island already covers"). The drop is global (final review 2026-11-11): whenever any rail display has a native island, the menu bar items drop those activities on every menu bar, the Studio Display's included, while a top island on another display (the Studio Display) keeps showing them in the island. Charging and low battery are included. The activity list drops `.hud`, `.accessory`, `.charging`, `.nowPlaying` and the Focus notice (`id == "focus"`; `EdgeChips.make`). The volume and brightness keys follow the pointer's display. The table below is what the native island covers:

| Activity | Today | With a native island |
|---|---|---|
| Volume and brightness | Island takes the keys and shows its HUD (`hud.hideSystem`) | The key tap lets the keys through and Island shows no HUD, so macOS shows its own |
| Focus changes | Island shows the Focus, and covers the macOS banner on `feat/cover-focus-banner` | Not shown, nothing covered |
| Bluetooth and AirPods connections | The accessory connect card | Not shown |
| Charging and low battery | The charging peek and the low battery notice (`powerAlerts`) | Not shown |
| Now Playing | The compact pill and the child circle | No indicator; Now Playing stays on the rail as a tool for its controls and the volume ruler |

`NativeIslandPolicy` (IslandCore, tested) answers `covers(_ kind: ActivityKind) -> Bool` and `lets keys through` from one input, whether such a display is active, and the arbiter drops covered activities before ranking. The settings for these features keep their values and show a line: "Shown by the Dynamic Island on this Mac." With the lid closed (clamshell on the Studio Display) no native island is showing, so Island's top island shows all of them as today.

### Moving the rail

Isaac 2026-11-11: "for the studio display arrangement it sits between the two displays, can we make it draggable so I can relocate it on demand?" He chose either edge, left or right, of the same screen, at any height. The Studio Display keeps its top island. On his desk the Studio Display sits to the right of the MacBook, so the MacBook's right edge is the inner edge between the screens.

- **Placement gains Left edge.** `IslandPlacement.leftEdge` (stored `"left"`). Settings, General offers Top, Left edge and Right edge for each display. The default is unchanged: Right edge on a built-in display with a camera cutout under 100 pt, Top elsewhere.
- **Height per display.** `island.edgeAnchors` holds `UUID=0.42,...`, a 0 to 1 fraction of the visible frame's height from its top, parsed as `PlacementStore` parses placements (damaged or non-finite entries dropped, sorted stable encoding, four places). The default is 0.5.
- **Everything mirrors on the left edge.** `EdgeRailMetrics` takes a side: on the left the window sits flush with the screen's left edge, the handle and hot zone hug x = 0, the label sits 10 right of the rail and the card 12 right of it. Every frame is the right edge frame mirrored about the window's vertical center line (x' = width - x - w). The tab's sloped shape mirrors, and so do the label's slide and the rail's slide in, always toward and away from the screen edge the rail lives on. The capture menu hangs right of the rail.
- **Click and drag the tab.** At rest the tab itself (its body plus the 8 pt slopes, `handleBounds`) takes the mouse, clicks and scrolls included; everywhere else stays click through. A press cancels a dwell still pending, and no dwell runs while it lasts. Pressed and released within 0.25 s and under 4 pt of movement is a click: from rest the rail opens on the tool nearest the pointer's height, as the dwell does; an open rail or card stays as it is. Held for 0.25 s the tab lifts (`EdgeTabPress`): it scales to 1.15 with a soft shadow, an open rail and any card fold away on `IslandMotion.collapse` at that moment and nothing opens until the drop, and a floating copy of the tab (a small click through, non-activating panel at the rail's level) follows the pointer, kept where it was grabbed, while the rail window hides its own tab. The floating tab and its shadow stay on that screen. Moving 4 pt or more before 0.25 s is neither a click nor a lift.
- **Dropping.** Releasing snaps the tab to the nearer side of the screen (the tab's center left or right of the screen's midline) at the tab's height, not the pointer's, clamped 40 pt clear of the visible frame's ends as `EdgeRailMetrics` clamps the anchor (`EdgeDrop`). A still hold and release lands where the tab was, which changes nothing and writes nothing. Otherwise the floating tab glides there on `IslandMotion.peekOpen`, then the placement and the anchor are written and the window manager places the rail again; the floating tab goes once the rail window shows its tab there, and the dwell waits until the pointer has left the hot zone once. Escape during a drag puts the tab back, even while Island is the active app, and so does a press whose release is lost. A drag never changes another display's placement and never sets Top.
- **Debug route.** `island://debug?rail=place&side=left|right&anchor=<0..1>` runs the same drop path (snap, preferences, re-place) for the first rail, for checks without a pointer.

Ruling on hover and press (Isaac 2026-11-11, through the controller and the branch review):

- Hover still opens the rail: resting on the hot zone, the tab included, for 0.15 s opens it as before.
- Holding the tab for 0.25 s lifts it, and an open rail and any open card fold away on `IslandMotion.collapse` at that same moment, so the rail folds away as the tab comes off the edge.
- A press on the tab cancels a dwell still pending, and no dwell runs while the press lasts.
- A click on the tab opens the rail on the nearest tool; on a rail that is already open it leaves it as it is.
- At rest the tab strip takes clicks and scrolls instead of the app behind it. That is the cost of being able to grab it.
- The tab keeps the grab offset: it stays under the finger where it was grabbed, and the drop uses the tab's center, not the pointer. A still hold and release lands where the tab was, which changes nothing and writes no preference.
- After a drop the dwell waits until the pointer has left the hot zone once, so the rail does not open by itself under the pointer that placed the tab.
- A press never outlives its button: if the release is lost (a screen lock, Mission Control, a hot corner), the press ends once the button has read up for 0.15 s, checked every 0.1 s, and a lifted tab goes back. The session resigning and the screens sleeping do the same. Escape puts a dragged tab back even while Island is the active app.
- The floating tab and its shadow stay on their own screen.

### Displays, full screen and Spaces

Everything the top island does for these carries over: one window per placed display, hidden on a display whose current Space is a full screen app's when "Hide in full screen apps" is on, on all Spaces, and moved when the display's frame changes.

## Testing

IslandCore, Swift Testing:

- `IslandPlacement.default`: built in display with a 59 pt gap gives Right edge; a 180 pt notch, an external display and a display with no gap give Top.
- `EdgeRailMetrics`: every frame in the table for the MacBook's 1736 x 1133 screen and the Studio Display's 2560 x 1440; clamping at the top and bottom of the visible frame; the anchor fraction round trip.
- `EdgeRailState`: rest to open only after the delay; scroll stops at both ends; a scroll with a level card open changes the level and not the selection; leaving for 0.3 s closes; Escape closes.
- Rulers: step sizes and clamping, the volume ruler sharing `MediaKeyStep` with the volume keys.
- `NativeIslandPolicy`: each covered kind is dropped and each other kind kept while a native island display is active; nothing is dropped with it off; the key tap passes the keys through only while it is active.

By hand on the MacBook Pro: no overlap with the native island; volume, brightness, Focus, AirPods and charging show once, in the native island; closing the lid brings them back to the Studio Display's island; the rail never opens while scrolling a web page at the right edge or dragging a window's right border; the handle survives a display change and a Space change; full screen hides it.

## Risks

- **Accidental opening.** Browsers and editors put scrollbars at the right edge. The hot zone covers only the handle's height plus 32 pt and needs the hover delay, and a drag in progress never opens the rail.
- **Window tiling.** macOS tiles windows dragged to the screen edge when "Drag windows to screen edges to tile" is on (it is off on Isaac's Mac). The rail ignores a window drag, so tiling still works.
- **Panel pages at 300 pt.** Some pages were laid out for the panel's width and need a one column fallback.
- **Native island changes.** If Apple opens the island to third parties later, Top placement can be revisited; the rail stays as an option.

## Build order

1. This spec and the prototype, for Isaac's sign off.
2. Placement setting, `EdgeRailMetrics`, the window on the right edge, rest and open states, tool icons and labels, cards from the existing pages. Fixes the clash.
3. Edge chips for live indicators and notices, `NativeIslandPolicy`, full screen. (Edge chips removed 2026-11-11, replaced by menu bar items.)
4. Scroll selection and haptics, rulers, the drop zone, Settings and the welcome tour's copy, a DMG.
5. Moving the rail: the left edge and dragging the tab to either edge at any height (Isaac 2026-11-11, branch `feat/rail-drag`).
