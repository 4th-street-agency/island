# Open the rail from anywhere on the edge: design

Date: 2026-11-17. Branch `feat/edge-trigger`. Builds on `2026-11-13-rail-rings-design.md` and
`2026-11-17-rail-tab-mode-design.md`; everything there holds unless this changes it.

## Intent

Isaac (2026-11-17): "rather than having one target for the rail, what if we just have the tool bar open when my mouse
hits the side of my screen and the rail grows out of it? Then, when I have a monitor plugged in, the sides that trigger
(left, right) update so that the monitor side doesn't trigger?" Why: "the tab can be easy to miss, just want a larger
target." He uses tab mode (`rail.rings` is off), so at rest the target is a 5 x 72 tab with a 6 x 120 hot zone.

Success: he throws the pointer at either free side of a rail display, at any height, and the rail grows out of the edge
right there, without aiming. Moving the pointer across to a plugged in monitor never opens it.

## Goals

- Any point along a free side edge of a display that uses the rail opens the rail.
- The rail grows out of the edge where the pointer hit it, on that side.
- An edge, or the part of an edge, that touches another screen never triggers, and this follows the screens as they are
  plugged in, unplugged or rearranged, with no setting.

## Non-goals

- No change to the top island on displays placed at the top, the cards, the menu bar items, or Settings.
- No new setting. (A switch can come later if he wants one.)
- Not a keyboard shortcut for the rail (still open separately).

## Anti-goals (a failure even if it works)

- The rail opens when he reaches for a scroll bar, a window's resize edge or a full width window's content near the
  edge.
- The rail opens as the pointer passes from the MacBook to the monitor.
- The rail jumps or slides along the edge after it has opened; it grows out where it is.

## Approaches

- **A. Opens where you hit the edge (picked by Isaac, 2026-11-17).** Whole free side, rail opens at the pointer's height.
  No aiming, tools next to the hand; tools sit at a different height each time.
- B. Whole free side opens the rail at its saved height. Fixed tool spots, but the pointer may be far from the rail and
  needs a new rule to keep it open on the way there.
- C. A taller hover area around the tab (about a third of the side). Smallest change; still a target to aim at.

## Design

### Which edges trigger (Claude's calls)

- Only displays whose placement is `left` or `right` (rail displays). Their left and right edges both count, whichever
  side the rail rests on.
- The trigger span of an edge is the visible frame's vertical extent (below the menu bar, above the Dock area), less
  every span where another screen's frame touches that edge (its opposite edge at the same x, overlapping in y). Only
  the overlapping part is removed: where screens of different heights meet, the rest of the edge still stops the
  pointer and still triggers. With Isaac's Studio Display to the right of the MacBook, the MacBook's right edge is
  removed where they overlap and its left edge works.
- A side the Dock sits on never triggers (pushing there reveals the Dock). Isaac's Dock is at the bottom, so today this
  removes nothing; it covers a later move of the Dock.
- Recomputed whenever the screen parameters change (plug, unplug, arrangement, resolution).
- Pure and tested in IslandCore: a function from a screen's frame, visible frame and the other screens' frames to the
  trigger spans per side.

### What counts as hitting the edge (Claude's calls)

- The pointer is on the edge: within 2 pt of the screen's outer column on that side, inside a trigger span.
- It pushes: the mouse keeps moving outward past the edge. macOS stops the pointer at the edge but still reports the
  motion (`NSEvent.deltaX` on `mouseMoved`). The push sums outward motion while the pointer stays on the edge; it resets
  when the pointer leaves the edge or moves 4 pt inward. The rail opens once the push reaches **16 pt**, a constant to
  tune by feel. Reaching for a scroll bar or resize edge stops at it and does not push past it.
- No mouse button is down (a window or file drag against the edge never opens it).
- Not while the rail is hidden (Hide Island, a full screen app with "Hide in full screen apps"), placing after a drop, or
  during a press on the rail.
- **Verify first:** before building on it, confirm macOS reports `deltaX` while the pointer is pinned at a screen edge
  from a global monitor (a probe that logs it, with Isaac pushing once). If it does not, fall back to resting on the
  edge for 0.3 s and tell Isaac before continuing.
- Resting on the tab (today's 6 x 120 hot zone and 0.15 s dwell) still opens the rail in place, as today. The dwell and
  the push both run; a push whose pointer height falls inside the tab's hot zone (or the rings rail's, rings on), on the
  side the rail rests on, opens it in place.
- After the rail closes (close delay, Escape, a click off it) the push is held until the pointer leaves the edge once
  (moves 4 pt inward or out of the trigger span), the way `EdgeDwellGate` holds the dwell after a drop, so pushing on
  never reopens it at once.
- Over a full screen app it behaves as the tab does today: it opens unless "Hide in full screen apps" hides the rail on
  that display.

### Where it opens (Claude's calls)

- On the side that was hit. If that is not the side the rail rests on, the window moves to that side for this opening
  only; the stored placement does not change.
- The pointer lands on the first row: the open rail is placed so its first row is centered on the pointer's height,
  then clamped 12 pt inside the visible frame at the top and bottom (the existing margin), so near the bottom it sits
  higher than the pointer. The row under the pointer is selected, as today.
- The stored anchor does not change; this placement lasts for this opening only.
- Both modes: with live activities on, the "first row" is the first row of the open rail, a ring row if any ring is
  showing. The rings rail at its rest place fades as the tab does.
- A rail opened away from its rest place cannot be lifted and dragged (its grab area is off); the drag starts from the
  resting tab or rings rail, as today.
- A screen change (plug, unplug, arrangement) while such a rail is open closes it, as a placement change does today.
- Hitting the edge within the tab's hot zone opens the rail in place, exactly as today.

### How it looks (Claude's calls)

- Opening: the rail's shape slides out of the edge (fully hidden to flush, the tab mode peek animation starting at the
  rail's whole 36 pt) while its body grows downward, together, on `IslandMotion.railOpen`. Reduce Motion: it fades in at
  full size.
- One rail on a screen at a time: while the rail is open somewhere other than its rest place, the resting tab (or the
  rings rail with live activities on) fades out, and fades back once the rail has closed.
- Closing: the reverse at the same spot (tools fade, body shrinks and slides back into the edge, `railClose` after
  `shrinkDelay`), then the rest tab or rings rail fades back in at its place.
- Hover, label, cards, clicks, Escape and the close delay work as on today's open rail.

### Unchanged

- The tab and the rings rail rest where Isaac dragged them; dragging still moves them (and picks their resting side).
- The menu bar live activity items.

## Constraints

- IslandCore stays pure and Swift Testing covered: trigger spans, the push accumulator, and the open placement for a
  pointer height are tested there. 989 tests pass today.
- Install with `bash scripts/install.sh`. Verify without moving Isaac's pointer: debug routes and tight crops of the
  edge only. A debug route opens the rail as if the edge were hit at a given side and height
  (`island://debug?rail=edge&side=left&y=<points from top>`). The push itself needs Isaac's hand once.
- Record and restore `island.placements`, `island.edgeAnchors` and `rail.rings` around any test. Never use
  `island://debug?breaks=reset|soon`.

## Left to the builder

- How the transient side and top are carried (metrics built with an override, or a separate open placement).
- How the push is fed (the existing global and local `mouseMoved` monitors already see every move).
- The exact cross fade timing between the resting tab and an open rail elsewhere.
