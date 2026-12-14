# Trackpad edge controls: design

Date: 2026-12-13. Branch `feat/trackpad-edge-controls`. Builds on the Volume and brightness HUD (`Sources/Island/Features/HUD`); everything there holds unless this changes it.

## Intent

Isaac (2026-12-13): "controls for the trackpad, such as being able to slide up and down on the right-hand side for volume and other tap controls." References: @aniketmohite_14 (slide along the edges for volume and brightness, corner taps for Play/Pause and Mute) and @osama_latrache's EdgeSlide (left brightness, right volume, bottom media strip, firm press to start). Reference frames are kept outside the repo (`~/Projects/_artifacts/island-trackpad-ref/`).

Success: on a MacBook trackpad he slides one finger up or down along the right edge and the volume follows his finger, with the island HUD showing the level; the left edge does the same for brightness; normal pointing, scrolling and system gestures feel unchanged.

## Goals

1. Right edge, one finger, vertical slide: output volume.
2. Left edge, one finger, vertical slide: built-in display brightness.
3. Corner taps: top-left (the corner nearest the keyboard on the left) toggles Play/Pause; top-right toggles Mute. Why these two: they are the two commands people reach for most without looking, they match the reference, and each is a toggle, so a misfire is undone by a second tap.
4. Feedback in the island through the existing HUD (same title, symbol and level bar as the volume and brightness keys). No new HUD style.
5. Works on the built-in trackpad and a Magic Trackpad; ignores the Magic Mouse.

## Non-goals (v1)

- No bottom media strip (previous, next) and no firm press mode from EdgeSlide. Can come later.
- No custom actions per edge, no remapping, no multi-finger edge gestures.
- No change to the existing HUD, media keys, or system HUD suppression.

## Anti-goals (a failure even if it works)

- Pointer jumps, stray clicks, or broken scrolling while using the trackpad normally.
- A palm resting on the trackpad while typing changes volume or brightness.
- Any new explanatory text, captions or helper copy in the UI (build standard: less is more).

## Gestures

Coordinates are normalized trackpad space, x 0 (left) to 1 (right), y 0 (bottom, nearest the user) to 1 (top, nearest the keyboard).

| Zone | Default size | Gesture | Action |
| --- | --- | --- | --- |
| Right edge | x >= 1 - edgeWidth, 0.12 <= y <= 0.88 | one finger, vertical slide | volume |
| Left edge | x <= edgeWidth, 0.12 <= y <= 0.88 | one finger, vertical slide | brightness |
| Top-left corner | x <= 0.12, y >= 0.88 | one finger, light tap | Play/Pause |
| Top-right corner | x >= 0.88, y >= 0.88 | one finger, light tap | Mute |

- edgeWidth default 0.08 (about 1.2 cm on a 14 inch MacBook trackpad), setting range 0.05 to 0.15.
- The 12% at each end of an edge is a dead zone for slides, so a slide never starts in a corner and a corner tap never starts a slide.
- A slide engages only if the finger lands inside the edge zone, it is the only contact, and it travels at least 0.04 vertically while its horizontal travel stays under half its vertical travel. Before that it is a normal touch.
- Once engaged, the slide owns the finger until lift-off, even if it drifts out of the zone. The level follows the finger relative to where the slide engaged: delta level = delta y x sensitivity (default 1.0, so a full edge height is 100%; range 0.5 to 2.0), clamped to 0 to 1. The level changes continuously while sliding, with no snapping, like the reference.
- A tap is one contact that lands in a corner zone, lifts within 250 ms, and moves less than 0.02 in total, with no other contact during it.
- Two or more contacts at any time cancel any candidate or active edge gesture. That keeps two-finger scrolling, the Notification Center two-finger swipe from the right edge, and three and four finger gestures untouched.

## Conflicts and how they are handled

- Pointer movement: a one-finger slide also moves the pointer. While a slide is engaged, Island detaches the pointer from the mouse with `CGAssociateMouseAndMouseCursorPosition(false)` and reattaches it on lift-off, cancel, sleep, or feature stop (always, including on errors). Movement before engagement (under 0.04) is accepted.
- Tap to click: with tap to click on, a corner tap is also a click at the pointer. v1 does not try to swallow that click. Corner taps are therefore off by default (two separate toggles in Settings) and Isaac can turn them on to judge. If they earn their place, a follow-up can suppress the synthetic click with an event tap.
- Notification Center swipe and Mission Control: multi-finger only, cancelled by rule above.
- Physical click in an edge zone: a press (button down) cancels any candidate, so click and drag near the edge works as before.

## Technical approach

- Raw touches come from the private MultitouchSupport framework (`/System/Library/PrivateFrameworks/MultitouchSupport.framework`), loaded with `dlopen` and `dlsym` at runtime, the same way Island already loads MediaRemote and DisplayServices. Functions: `MTDeviceCreateList`, `MTRegisterContactFrameCallback`, `MTDeviceStart`, `MTDeviceStop`, `MTUnregisterContactFrameCallback`. If the framework or any symbol is missing, the feature reports unavailable and does nothing; it never crashes.
  - Risk, stated plainly: this is undocumented private API. Apple can change the touch struct layout or remove symbols in any macOS update; it is fine for a from-source internal tool (Island is not on the App Store) but would be rejected by App Review. Read only the fields we need (identifier, state, normalized position, size) and validate ranges.
- The frame callback runs on a private thread. It does no UI work: it converts each frame into plain `TouchFrame` values and hands them to the main actor.
- Pure logic lives in `IslandCore` (no AppKit, fully unit tested): `TrackpadEdgeZones` (hit-testing from settings), `TrackpadGestureRecognizer` (state machine: idle, candidate, sliding, tap candidate; input frames, output actions `.slide(edge, deltaLevel)`, `.tap(corner)`, `.engage`, `.release`), and the level mapping.
- The app side (`Sources/Island/Features/Trackpad/`) owns the MultitouchSupport bridge, pointer detach, and applying actions through the existing `AudioOutput` and `DisplayBrightness` helpers and the Now Playing `togglePlayPause` command, and shows the result through the HUD feature's existing show path. Island's own level changes must not double fire the HUD (reuse the HUD's existing "Island set this level" mechanism).
- Devices: register every multitouch device that is a trackpad (built in or Magic Trackpad); re-scan on wake and when an input device connects or disconnects. Stop all devices and reattach the pointer on feature stop and app quit.
- Palm rejection: ignore contacts whose size (major axis) is above a palm threshold, ignore any frame with two or more contacts, and require landing inside the zone (a resting palm drifting into the zone never engages).

## Permissions

- MultitouchSupport, CoreAudio volume, DisplayServices brightness, MediaRemote and `CGAssociateMouseAndMouseCursorPosition` need no TCC permission in a non-sandboxed app as far as known. Unverified on macOS 15 and 26 with the hardened runtime: whether reading raw touches needs Input Monitoring. If it does, the feature shows as needing permission and uses Island's existing permission pattern (Grant button, no extra copy).

## Settings (required, Isaac 2026-12-13: "Make sure to add a section in the settings to config it")

- A new FeatureSwitch `trackpad` (Settings > General > Features), off by default.
- A dedicated Settings sidebar page, `SettingsPage.trackpad`, titled "Trackpad", symbol `hand.point.up.left.fill`, placed after "Volume and brightness". It follows the existing SettingsPage pattern (`title`, `symbol`, tint, `placement(of:)`, `visiblePages`). Controls, labels only, no descriptions, captions or helper text:
  - Volume (right edge): toggle, default on.
  - Brightness (left edge): toggle, default on.
  - Play/Pause (top-left tap): toggle, default off.
  - Mute (top-right tap): toggle, default off.
  - Sensitivity: slider 0.5 to 2.0, default 1.0.
  - Edge width: slider 0.05 to 0.15, default 0.08.
- New PrefKeys use `trackpad.*` names (`trackpad.volume`, `trackpad.brightness`, `trackpad.tapPlayPause`, `trackpad.tapMute`, `trackpad.sensitivity`, `trackpad.edgeWidth`) plus `feature.trackpad`, and each belongs to the Trackpad page in `placement(of:)`. Changing any control applies live (no relaunch).
- Not added to the welcome tour in v1.

## Test plan

- Unit (swift test, IslandCore): FeatureSwitch and SettingsPage tests cover the new switch, page and placement of every trackpad PrefKey; zone hit-testing at boundaries for each edge width; dead zones; slide engages only after vertical travel and only with one contact; second contact cancels; drift out of the zone keeps the slide; delta-to-level mapping with sensitivity and clamping; tap timing and movement thresholds; corner taps ignored when disabled; button-down cancels.
- Build: `swift build` and `swift test` clean; `scripts/build-app.sh` builds the app.
- Manual on hardware (cannot run headless, unverified until Isaac tries it): right edge volume up and down with HUD; left edge brightness; pointer stays still during a slide and is free after; typing with palms on the pad changes nothing; two-finger scroll and Notification Center swipe unchanged; corner taps when on; Magic Trackpad plug and unplug; sleep and wake.

## Risks

1. Private API breakage on a macOS update (feature goes unavailable; app keeps working).
2. Pointer left detached if a code path misses reattach: guarded by reattach on every exit path and on quit.
3. Accidental changes from palms: mitigated by single contact, size threshold, land-in-zone, and travel threshold; tunable via edge width.
4. Corner tap also clicks with tap to click: corner taps off by default.
