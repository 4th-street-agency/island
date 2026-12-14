# Trackpad window layouts: design

Date: 2026-12-13. Branch `feat/trackpad-window-layouts`, off main at 69b58ea (edge controls, force gate, held clicks and the settings demo, PR #3). Everything in `2026-12-13-trackpad-edge-controls-design.md`, its "Force gate (2026-12-13)" section included, still holds unless this changes it.

## Intent

Isaac (2026-12-13):

- "setup shortcuts for window management: double tap with 2 fingers = split two top most windows side by side; double tap with 3 fingers: 3 windows, 2 in quarters (right side) and one half on left side; double tap with 4 fingers: 4 windows in quadrants"
- "lets hide the gestures and shortcuts under a layer of force so accidental touches don't trigger it"

Success: with Two windows on, Isaac rests two fingers anywhere on the trackpad, presses deep until the haptic, lifts, and does it again. The two frontmost windows on the screen under the pointer fill its left and right halves. The pointer never moves and no click (left or right) reaches an app. Three and four fingers do the same for their layouts. Scrolling, swipes, pinches, ordinary right clicks and the edge gestures feel unchanged.

## Gesture

A layout tap is two force presses with the same number of fingers (2, 3 or 4), each lifted cleanly, the second landing soon after the first lifts. Coordinates are normalized trackpad space as in the edge spec.

| Value | Default | Meaning |
| --- | --- | --- |
| Fingers | 2, 3, 4 | Two, Three, Four windows. One finger is never a layout; five or more block the press. |
| Land window | 0.10 s | Every contact of a press lands within 0.10 s of its first contact. A contact landing later blocks the press until every finger lifts. |
| Arm | every contact at or over the Press firmness threshold | Light 150, Firm 300, Deep 500 raw MT units (the edge gestures' setting and pressure source, offset 52). |
| Earliest arm | first landing + 0.10 s | The count is settled before the press can arm, so a late third finger is never read as two. |
| Travel before arming | 0.04 | Any contact moving this far from where it landed makes the press pointer motion (scroll, swipe, pinch) until every finger lifts. |
| Movement while armed | under 0.03 | Every contact stays within 0.03 of where it was when the press armed. |
| Press length | 1.0 s | From arming to the last finger lifting. |
| Double tap gap | 0.5 s | From the first press's last lift to the second press's first landing. |

### Arm, defined for N fingers

The press arms on the first frame where all of these hold: the frame is at least 0.10 s after the first landing; it has 2, 3 or 4 contacts and that count's layout is on; every contact landed inside the land window; no contact is a palm (size over 16, the edge recognizer's palm size); no contact has moved 0.04 from its landing; the edge recognizer is not armed; and the lowest pressure among the contacts is at or over the threshold.

The lowest pressure (every finger past the threshold) is the conservative choice. The sum would arm on four resting fingers (4 x 91 = 364, over Firm), and the highest would arm on one hard finger among resting ones. Whether per contact pressure reaches Deep when the force is shared by three or four fingers is unknown (hardware calibration, below).

### After arming

- The press stays armed at any lighter pressure until every finger lifts (the edge gate's hysteresis). Arming plays the haptic and holds the pointer exactly as an edge arm does (`.arm`, `.disarm`).
- The press counts if it lifts within 1.0 s of arming, no contact moved 0.03 from its arm point, and no contact was added after arming. Fingers may lift in any order; the last lift ends the press.
- A first press that counts waits for a second. A second press that counts, with the same finger count, lands within 0.5 s of the first's last lift and whose layout is still on, fires the layout on its last lift, then disarms: `[.layout(n), .disarm]`.
- A press that does not count disarms and does nothing; the next press is a first press. A second press with a different count, or landing after the gap, is a first press of its own.
- Silent frames: a candidate is dropped after 0.3 s and an armed press disarmed after 1.5 s (the edge watchdogs). Reset (sleep, rescan, stop) disarms. Turning a count off mid press leaves the press armed and inert until it lifts.

### With the edge gestures

- A second recognizer, `TrackpadLayoutRecognizer`, is fed the same merged frames as `TrackpadGestureRecognizer`, composed in `TrackpadInputCore`. The edge recognizer is unchanged: two or more contacts still cancel it.
- One finger is always the edge recognizer's. If it arms in an edge or corner and more fingers land, the layout recognizer blocks that press, so there is never a second arm. If a layout press arms, the edge recognizer is already blocked by the second contact.
- Layout taps work anywhere on the pad, edge bands and corners included.

## Clicks and the pointer while armed

The PR #3 event tap covers layout presses through one combined hold phase: armed if either recognizer is armed, else candidate if either is a candidate, else idle.

- A layout press is a candidate while 2 or more contacts are down, the count could still become an enabled layout (it is at most the largest enabled count) and the press is not blocked. One finger on the pad body is never a candidate, so ordinary one finger clicks are never held.
- A two finger physical click is a right click (secondary click), so the tap now also sees right mouse down, up and dragged (CGEvent types 3, 4, 7). They follow the left button's rules with their own down and up pairing: held while a candidate, dropped and their up swallowed on arm, replayed in order otherwise, never a down without its up.
- Cost, stated plainly: while any layout toggle is on, a right click made with two resting fingers is held until its up (then replayed at once) or 250 ms, whichever is first. A deep press slower than 250 ms lets its first level click through (the edge gate's known limit), which for two fingers can open a context menu.

## Layouts

On the screen under the pointer (`NSEvent.mouseLocation`; the pointer is held still while armed, so this is where it was when the press armed), inside that screen's `visibleFrame` (menu bar and Dock excluded). Splits round down: the left or bottom part gets `floor(size / 2)` points and the right or top part the rest, so slots never overlap and fill the frame exactly. No gaps.

| Layout | Slots, in window order |
| --- | --- |
| Two | left half, right half |
| Three | left half, top right quarter, bottom right quarter |
| Four | top left, top right, bottom left, bottom right quarters |

- Window order is front to back. The frontmost window takes the first slot.
- Fewer windows than slots: the windows there are fill the first slots in order (Four with three windows leaves the bottom right quarter empty). One window, or none: nothing moves.
- Windows are not raised, focused, hidden or minimized, and there is no undo.

## Choosing and moving windows

- Candidates: `CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)`, front to back, keeping windows with layer 0, alpha over 0, both sides at least 80 points, an owner that is not Island, and whose largest overlap among the screens is the target screen. On screen only leaves out minimized windows, hidden apps and other Spaces. Windows on other screens are never moved.
- CG to AX: for each candidate, `AXUIElementCreateApplication(pid)` and its `kAXWindowsAttribute` (messaging timeout 0.25 s, as `FocusBannerWatcher` does). An AX window can match when its subrole is `kAXStandardWindowSubrole`, it is not minimized or full screen, its position and size are settable, and its frame (`kAXPositionAttribute`, `kAXSizeAttribute`) is within 2 points of the CG bounds on every side. Several matches: the one whose title equals the CG title (`kCGWindowName`, present only with Screen Recording), else the first in the app's AX order. An AX window is used at most once.
- Mismatch: a candidate with no matching AX window (a panel, a non standard window, an app that does not answer in time) is skipped and the next candidate fills its slot. Matching stops once every slot has a window.
- Coordinates: CG and AX use the top left of the primary screen (`NSScreen.screens[0]`) as origin with y down; AppKit uses its bottom left with y up. A slot in AppKit space becomes AX space as `x, primaryHeight - maxY, width, height` (`CaptureGeometry.cgRect(fromAppKit:primaryHeight:)`, already tested), which is negative above or left of the primary screen.
- Moving: size, then position, then size again (an app may refuse a size that does not fit where the window still is), each with `AXValueCreate`. The window list and AX work run on one serial background queue, so a slow app never stalls main or the touch threads; the screen rects and pointer are read on main first.
- Pure parts in IslandCore with tests: slot geometry, the AppKit to AX conversion for each slot, the screen under a point, parsing a CG window dictionary, choosing candidates, and assigning candidates to AX windows.

## Settings

- Three toggles on the Trackpad page, labels only, all off by default: "Two windows", "Three windows", "Four windows". They sit in their own untitled group below the existing group and above the Accessibility row.
- PrefKeys `trackpad.layoutTwo`, `trackpad.layoutThree`, `trackpad.layoutFour`, placed on the Trackpad page, applied live. With only layouts on, the feature still runs (`TrackpadOptions.anyEnabled` includes them).
- No new text besides the three labels. Press firmness applies to layouts too.
- The demo is unchanged: it shows the edge and corner gestures only.

## Permission

- Moving windows needs Accessibility, the same grant as the click tap. The page's existing Accessibility row ("Needed", "Grant") covers both; nothing new is added.
- Without the grant a layout tap still arms (haptic, pointer held) but moves nothing; Island logs that once.
- Window titles need Screen Recording; without it matching uses frames only.

## Clashes with macOS gestures (carry into the PR description)

- A two finger double tap is macOS Smart zoom, and a three finger tap is Look up (when set to Tap with three fingers). Layout taps are deep physical presses, not light taps, so the force gate avoids most clashes. With Force Click off in Trackpad settings, Look up does not fire on a deep press.
- Two finger right click, scrolling, Mission Control and App Expose swipes, Launchpad and Show Desktop pinches all move or are light: movement of 0.04 cancels a layout press before it arms, and a held right click is replayed.

## Non-goals

- No other layouts, no custom slots, no gaps, no per screen choice, no undo, no window raising or focusing.
- No layouts across screens or Spaces; no full screen or minimized windows.
- No `_AXUIElementGetWindow` (private CG id lookup); matching is by pid, frame and title.
- No change to the edge gestures, the HUD, the demo or the welcome tour. No swallowing of scroll or Smart zoom events.

## Needs hardware calibration (unverified until Isaac tries it)

- Whether every finger of a three or four finger press reaches the threshold (lowest pressure rule), per firmness. If it is out of reach, the fallback is the mean of the contacts.
- The 0.10 s land window, the 0.5 s gap, the 1.0 s press length and the 0.03 movement limit.
- That a two finger deep press arrives as right mouse down and up, that the hold catches it, and that Smart zoom and Look up stay quiet.
- Whether three finger drag (Accessibility setting) sends a down before 0.04 of travel.
- Window moves in Chrome and Electron apps (if they land wrong, add Rectangle's `AXEnhancedUserInterface` toggle) and apps with a minimum size larger than a quarter.

## Test plan

- Unit (swift test, IslandCore): the layout recognizer (counts, staggered landing, late finger, lowest pressure arm, land window, movement, press length, gap, different count, disabled count, palm, five fingers, watchdogs, reset, settings change, hold phase); right button rules in the event hold machine; the input core composition (combined phase, held right click dropped on arm and replayed on scroll, edge armed press never arms a layout, one finger clicks never held); layout geometry and conversion on screens left of and above the primary; candidate choice and AX assignment; options, PrefKeys and placement.
- Build: `swift build`, `swift test` and `scripts/build-app.sh` clean.
- Manual on hardware (Isaac): each layout on the built in trackpad and a Magic Trackpad, with two screens; no click or pointer movement leaks; scrolling, swipes and right clicks unchanged.
