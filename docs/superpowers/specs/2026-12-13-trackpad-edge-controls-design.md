# Trackpad edge controls: design

Date: 2026-12-13. Branch `feat/trackpad-edge-controls`. Builds on the Volume and brightness HUD (`Sources/Island/Features/HUD`); everything there holds unless this changes it.

2026-12-13 (later): Sensitivity is superseded by `2026-12-13-trackpad-full-range-osd-design.md`. The level now follows the finger's absolute position and the Sensitivity setting is removed.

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

## Force gate (2026-12-13)

Added after the first hardware run. This section supersedes the v1 non-goal "no firm press mode", the "light tap" corner rule, and the tap to click note under Conflicts. Everything else above still holds unless this changes it.

### Intent

Isaac (2026-12-13):

- "lets hide the gestures and shortcuts under a layer of force so accidental touches don't trigger it"
- "set to max pressure--when I press the trackpad there is the first level click, then a deeper press with feedback--lets target that deepest layer"
- "the force click shouldn't move the mouse but should just activate gestures"
- "add a visual demo to the trackpad settings panel"

Success: resting, brushing or clicking near an edge or corner does nothing new. Pressing deep in an edge until the haptic, then sliding, changes the level while the pointer stays exactly where it was and no click reaches the app underneath. A deep press in an enabled corner fires its action with no click and no pointer movement.

### Behaviour

- The gate is on by default and covers every trackpad gesture: edge slides, corner taps, and any later gesture (window layout taps included).
- A candidate (one finger that landed in an enabled edge or corner zone, under the existing landing rules) arms only when its pressure reaches the arm threshold. Before it arms it is an ordinary touch: if it travels 0.04 or more from where it landed, it is pointer motion and can never arm until every finger lifts.
- Hysteresis: once armed, the contact stays armed at any lighter pressure until it lifts. The release level is a fixed floor far below every arm threshold, so only a lift (or a reading under the floor, which is a lift in progress) disarms.
- Armed edge: the slide engages after 0.04 of vertical travel measured from where the contact armed, with the existing sideways rule (widest sideways excursion under half the vertical travel). The level then follows the finger as before.
- Armed corner: the tap fires when the contact lifts, if it moved less than 0.02 since arming and lifted within 1.0 s of arming. A light tap in a corner never fires, and the 250 ms light tap rule no longer applies while the gate is on.
- Armed but neither (it moved sideways in an edge, or moved in a corner): it stays armed and does nothing until every finger lifts. The pointer stays still and clicks stay swallowed for that press.
- A second finger or a palm while armed ends any slide (as before) but the press stays armed until every finger lifts.
- A physical click (button down) no longer cancels a gated candidate: the first level click is part of a deep press.
- When the gate arms, Island plays a haptic: `NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)`.

### Pressure

- Source: the MultitouchSupport touch record, a Float at byte offset 52 (`pressureOffset = 52`). Probe data on Isaac's built in trackpad (family 111): resting or light touch 42 to 91, ordinary presses 207 to 487, a hard press 714. Offset 48 always read 0, and the Float at 92 was a constant of about 0.004, so neither is used.
- Not finite or negative reads as 0. The contact carries `pressure` alongside its position and size.
- `NSEvent` pressure stage 2 is not the signal: Isaac turned System Settings > Trackpad > Force Click off, and the raw MT pressure works either way.

| Press firmness | Arm threshold (raw MT units) |
| --- | --- |
| Light | 150 |
| Firm | 300 |
| Deep (default) | 500 |

- Release floor: 30 (below the resting floor of 42).
- These are estimates from one probe session and need calibration on hardware. Deep is meant to sit at the force click layer, above an ordinary first level click (207 to 487) and below a hard press (714).

### No pointer movement and no click while armed

- An active `CGEventTap` at session level (`.cgSessionEventTap`, `.headInsertEventTap`, `.defaultTap`) on its own thread and run loop, the way `MediaKeyTap` runs. It sees left mouse down, left mouse up, mouse moved, left mouse dragged and pressure (NSEvent type 34) events.
- From the moment a finger lands in a zone as a candidate until it arms or becomes pointer motion, the tap holds back left mouse down and up (and any drag or pressure event after a held down, to keep order).
- If the candidate arms, held events are dropped and the tap swallows mouse moved, dragged, down, up and pressure events until every finger lifts.
- If the candidate does not arm (pointer motion, a lift, or the button coming back up), held events are replayed at once, in order, so normal clicks near the edges still work. A click that comes up before any arm is replayed as soon as the up arrives.
- Maximum hold: 250 ms from the first held event. After that the held events are replayed and the rest of that press passes through, even if it arms later.
- Pairing: a down that was delivered always has its up delivered; a down that was swallowed always has its up swallowed, even if the up arrives after the lift frame. No down is ever left without its up.
- Replays are posted at the session tap with a marker in `eventSourceUserData`, and the tap passes marked events straight through. Button events that arrive while a replay is still being posted join the end of that replay, so order is kept.
- Disabled by timeout or by user input: if Accessibility is still trusted, the tap re-enables at once and replays anything it held. The tap is removed on feature stop and on quit, after replaying anything it held.
- Backstop: on arm the pointer is also detached with `CGAssociateMouseAndMouseCursorPosition(0)`. On disarm it is warped back to where it was at arm time if it moved, then reattached. Every existing exit path (lift, watchdog, sleep, rescan, settings change, stop, quit) disarms.

### Ordering and threads

- One lock guards one pure state value in IslandCore (`TrackpadInputCore`): the frame merger, the gesture recognizer, the event hold machine and an ordered outbox of actions. The lock is held only while that value changes (no I/O, no thread hops, no waiting), so neither the MultitouchSupport thread nor the tap thread ever blocks on main.
- The MultitouchSupport callback feeds each device's contacts straight into the core on its own thread, so a finger landing is known before the click it leads to reaches the tap. There is no main thread hop between a touch and the hold decision.
- The tap callback asks the core for a verdict on each event (pass, swallow, or hold) and keeps copies of held events itself, each with the sequence number the core gave it. A replay or drop decided on another thread carries "through sequence N" and is performed on the tap thread with `CFRunLoopPerformBlock`.
- The 250 ms deadline is a run loop timer on the tap thread.
- Main drains the outbox in order and applies actions (levels, HUD, haptic, pointer), so actions always apply in the order the state changed, whichever thread caused them. Main's own inputs (the watchdog tick, settings changes, reset) go through the same lock.

### Settings

- "Press firmness" on the Trackpad page: a segmented control, Light / Firm / Deep, default Deep. New PrefKey `trackpad.pressFirmness` (values `light`, `firm`, `deep`), placed on the Trackpad page, applies live.
- Exactly one line of text on the page besides labels, shown with Press firmness: "Turn off Force Click in Trackpad settings."
- No force gate on/off toggle in the UI (open decision 1).
- Accessibility: when not granted, a row "Accessibility" with a one word status "Needed" and a "Grant" button (the HUD page's pattern: open Privacy and Security, Accessibility; follow the grant while the page is open). The row is hidden once granted.

### Permission

- The tap needs Accessibility, checked with `AXIsProcessTrusted()` exactly as `MediaKeyTap` and `HUDFeature` do; the feature watches for the grant and for its revocation the same way.
- Without the grant, gestures still work behind the force gate and the pointer backstop still applies, but clicks are not held or swallowed. Island logs that once.

### Demo

- A small animated trackpad outline at the top of the Trackpad page, in the existing dark preview card and flat settings style. For each enabled edge a finger presses (a ring fills, then marks armed) and slides up; for each enabled corner it presses deep in place. It follows the settings live, edge width included.
- Labels only (Volume, Brightness, Play/Pause, Mute beside their zones), no captions. With Reduce Motion it is a still illustration.
- The timeline and the zone geometry are pure IslandCore code with tests.

### Non-goals

- No change to the gestures themselves (zones, sensitivity, level mapping), the HUD, or the media keys.
- No reading of NSEvent force stages, no Force Click detection, no per gesture firmness.
- Not in the welcome tour.

### Needs hardware calibration (unverified until Isaac tries it)

- The three arm thresholds and the release floor, on the built in trackpad and on a Magic Trackpad.
- Whether pressure at offset 52 holds on a Magic Trackpad and other families.
- Whether swallowing mouse moved at session level keeps the cursor still, or only the detach does.
- That the first level click arrives after the landing frame (it should, by tens of milliseconds) so the hold catches it, and that 250 ms covers a deliberate deep press.
- The 1.0 s corner hold limit and the haptic's feel.
