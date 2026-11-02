# Island on all displays: design spec

Date: 2026-11-02. Branch: `feat/all-displays`. Asked by Isaac: "add the option to show island on all active screens, not just the primary display".

## Why

Isaac works on a MacBook with a notch and a 5K Studio Display (no notch, 30 pt menu bar). Today the island lives on one display, chosen in Settings, General ("Show the island on": Main display, Built-in display, or a display by name). When he looks at the other screen, the island, its live activities and its notices are not there.

## Goals

- A new choice, "All displays", in the "Show the island on" picker (stored value `all` in `island.display`). The default stays Main display.
- With All displays, every connected display has its own island, sized for that screen: the notch shape on the MacBook, the floating capsule on the Studio Display. Islands come and go as displays connect, disconnect or change.
- Every island shows the same live activity, the same child circle and the same peeks and notices, at the same moment.
- Hovering or clicking opens the panel only on the display you are using. The other islands stay compact.
- With any other choice, Island behaves exactly as it does today: one island on one display.
- The picker stays current: its display rows rebuild when screens change, a chosen display that is unplugged keeps a "<name> (disconnected)" row, and two displays with the same name read "<name>" and "<name> 2".

## Non-goals

- Settings per display (a different look or different features on each screen).
- A panel open on two displays at once, or two independent islands with their own state.
- Moving the panel between displays while it is open.

## How it works

**Which displays get an island** (`DisplayChoice.islands(for:screens:)`, IslandCore). Screens are in `NSScreen.screens` order, so the first is the menu bar display. `main` (and an empty value) is the first screen; `builtin` is the built-in panel, else the first; `all` is every screen; a display ID is that display, else the first (a disconnected choice falls back to the main display, as before); no screens gives no islands, and Island keeps the windows it has until a screen comes back.

**Windows.** `IslandWindowManager` (owned by `AppDelegate`) keeps one `IslandWindowController` per island display, keyed by display ID. It creates and removes them on `didChangeScreenParametersNotification` and on a change of the display choice (read on the next run loop turn after a defaults change, never inside a view update). With a single island it moves the one window it has instead of making a new one, so the single-display behaviour is unchanged. Each controller positions its panel at the top center of its screen and gives its views that screen's `ScreenLocator.metrics(for:)`.

**Shared state, drawn per display.** There is still one `AppModel`, one `ActivityHub`, one `ActivityArbiter` and one `IslandStateMachine`. What each window draws lives in an `IslandScene` (one per window): its metrics, shape, primary activity, child circle and its split animation, hover and press scale, and content key. `AppModel.refresh` asks the arbiter once with the active display's style (asking starts a notice's clock), then fills every scene: a scene of the other style asks the arbiter again without starting any clock, so the side circle placement follows each window's own style. A break live activity that prefers the side circle is the side circle only on a notched island; on a floating island it is a normal pill. `AppModel.metrics` stays, as the active display's metrics, for Settings previews.

**The active display** (`ActiveDisplay`, IslandCore). `AppModel.activeDisplayID` is the display whose island follows the state machine's hover and open states.

- The pointer entering, clicking or dragging onto a display's island makes that display active.
- Opening from the menu bar item or a debug URL (a swipe down sent while closed) uses the display under the pointer.
- When the active display goes away, the panel closes and the active display becomes the one under the pointer (else the first island). With a single island it is always that island and nothing closes, as before.
- When the active display changes while the panel is open, the panel closes first: the panel never jumps from one display to another.
- Only the active island follows the machine. Every other island draws `IslandStateMachine.passive`: the same drag state, never open and never hovered, so it shows the collapsed form of the same primary (compact, compactWide or peek) with its child circle, and no hover or press scale.

**Per display behaviour.**

- One `MouseTracker` hit tests every island window: clicks pass through everywhere except each island's own shape and child circle, and a hover reports which display it is on.
- Full screen: an island hides only on the display where the frontmost app is full screen (`AppModel.hiddenForFullScreen`, a set of display IDs). `frontmostIsFullScreen`, which pauses screen breaks, still means "on any display".
- Hide from screenshots and screen sharing applies to every island window.
- Dragging: one `DragWatcher` for all windows. While something is dragged, every island shows the drop zone and takes drops into the tray; a drag over an island makes that display active.
- The capture menu drops from the active display's island (`capture.menuAnchor`), and `capture.pointerIsOverIsland` asks about the active island.
- Escape works on whichever panel is key; only the active window watches Escape globally while the panel is open.

**Picker rows** (`DisplayPickerRows.rows`, IslandCore). Main display, Built-in display, All displays, then each connected display by name, a second display of the same name suffixed " 2" (then " 3"), then a "<name> (disconnected)" row when the stored choice is a display that is not connected. The name of a chosen display is remembered in `island.displayName` (stored, no control) so the disconnected row can say which one; without it the row reads "Display (disconnected)". The General page rebuilds the rows when screens change.

**Debug.** `island://debug?displays=list` logs each island window's display ID, name, frame, style and whether it is active (Logger subsystem `com.4thstreet.island`, category `display`).

## Rulings (the lead's calls, 2026-11-02)

1. The default stays Main display (`main`).
2. One shared state; the panel opens on one display only.
3. Peeks and notices are mirrored on every island at once.
4. Full screen hiding is per display.
5. No per-display settings.

## Readings made while building (for review)

- During a drag, every island shows the drop zone (the drag is not a hover or open state, so passive islands follow it too). The panel stays open on the active display as before, with the Tray tab as the targets.
- The capture card and the recording controls card are the primary's own shape, so they show on every island like any other primary; their buttons answer on the island the pointer is on.
- The debug notch simulation (`forceNotch=on`) applies to every island.
