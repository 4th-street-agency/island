# Rail without rings (tab mode): design

Date: 2026-11-17. Branch `feat/rail-tab-mode`. Builds on `2026-11-13-rail-rings-design.md`; everything there holds
unless this changes it.

## Intent

Isaac (2026-11-17): "I may just want to use the rail as it was before and just have the live activities in the menu
bar to free up screen real estate." A switch turns the rail's rings off. Off, the rail rests as a slim tab the size of
the old one and the live activities show only in the menu bar, as they already do.

## Approaches

- **A. Old tab at rest, today's rail open (picked by Isaac, 2026-11-17).** 5 pt at rest, the most screen freed;
  opens into the rail he approved on 2026-11-13.
- B. Today's rail with every ring hidden: 36 x 132 at rest. Frees little width.
- C. The old tab and the old floating 44 pt capsule rail, exactly as before. Two rail designs to keep alive, and it
  brings back the look he replaced.

## Design

- **Setting**: Settings > General > Display, a toggle "Show live activities on the rail", caption "Off, the rail rests
  as a slim tab and your live activities show only in the menu bar." Preference `rail.rings`, default on (nothing
  changes until he flips it). One switch for every display. The menu bar items are untouched.
- **Rings off**: no rings are computed or drawn; the layout has no ring rows, so Now Playing, Calendar and Breaks are
  plain 36 pt rows at the top of the open rail, before Timer (the existing all-rings-hidden layout). No divider.
- **The tab (Claude's call)**: the rest form is today's rail shape with a 46 pt body, pushed 31 pt toward the screen
  edge, so only its inner 5 pt show: 5 wide and 72 tall (the old tab's 56 plus two 8 pt flares), its ends the rail's
  own S curve. Measured on the curves: the top shoulder is 5 pt from the edge 41 below its start and the bottom
  shoulder 13 after its start, so the tab runs from `top + 41` to `top + 54 + 46 + 13`.
- **Opening**: the same shape slides 31 pt out of the edge and grows its body downward on `railOpen`, together, so the
  tab becomes the rail. Closing reverses on `railClose` after the tools fade (`shrinkDelay`), as today. Reduce
  Motion: the tab stays and the open rail fades in at full size over it.
- **Where it sits**: the rail's `top` is the same in both modes (the anchor still centers the full rings form), so the
  open rail lands in the same place whichever way the switch is set. A drop stores the anchor that puts the tab where
  the floating copy was.
- **Hover and grab**: the hot zone is the old one, 6 wide at the edge and 120 tall centered on the tab; a press there
  holds to lift as today. The floating drag copy draws the tab.
- **Outline**: the hairline follows the visible curve, as today.

## Left to the builder

How the peek offset is animated and clipped; the floating copy's drawing of the tab.
