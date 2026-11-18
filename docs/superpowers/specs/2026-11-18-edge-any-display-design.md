# Any free edge opens the rail: design

Date: 2026-11-18. Branch `feat/edge-any-display`. Builds on `2026-11-17-edge-trigger-design.md` and the hidden rest
tab (0.10.1); everything there holds unless this changes it. Approved by Isaac 2026-11-18 ("approved, go
subagent-driven").

## Intent

Isaac (2026-11-18): "rather than placing the rail, can we just have any edge trigger it? except for 'joined' edges
between a laptop and monitor. For example, my macbook is sitting open to the left of my monitor. The rail triggers
when the mouse hits the left side of my macbook screen. I'd also like the right side of the monitor screen to
trigger it as well."

Success: with the MacBook left of the Studio Display, pushing the MacBook's left edge or the Studio's right edge
opens the rail there. The edge they share never does.

## Approaches

- **A. Every chosen display gets a rail window for its free edges (picked).** Displays set to Top keep their top
  island and gain a rail that only opens from a push; nothing rests on their edges.
- B. Drop the Top / Left / Right placement and the top island on external displays: one model everywhere, but it
  removes the top island Isaac uses on the Studio. Not asked for.
- C. Move the Studio to a rail placement: loses its top island the same way.

## Design (Claude's calls, approved)

- Every display chosen in "Show the island on" whose edges have a free span (`EdgeTrigger.spans`) gets a rail. Edge
  displays (placement Left or Right) keep theirs exactly as today, free span or not.
- **On a Top display** the top island stays. Its rail never rests on screen: no tab, and no rings rail even with live
  activities on (the top island shows them). It opens only from a push on a free edge and opens where the push lands,
  as an away rail does. It cannot be dragged or placed.
- **One thing open per display:** a rail opening on a display closes that display's open top island panel, and the
  panel opening closes that display's open rail.
- What routes to "the rail" keeps meaning the edge displays' rails only: the panel route (`opensOnRail`), the menu bar
  live activity items (shown only while an edge display has a rail), and the debug routes `rail=open|card|place`.
- The debug route `rail=edge` takes an optional `display=<CGDirectDisplayID>` to pick the rail; without it, the first
  edge display's rail, else the first rail.
- No Settings change: the Top / Left edge / Right edge picker stays. On a Top display it now means island at the top
  plus edge pushes.

## Anti-goals

- The Studio's top island changes look or behavior at rest.
- The menu bar items appear on a setup with no edge display.
- A push across the shared MacBook / Studio edge opens anything.

## Constraints

- IslandCore stays pure and Swift Testing covered; 1024 tests pass today.
- Install with `bash scripts/install.sh`. Verify with debug routes and tight crops only; never move Isaac's pointer.
  Record and restore `island.placements`, `island.edgeAnchors` and `rail.rings` around tests. Never use
  `island://debug?breaks=reset|soon`.
