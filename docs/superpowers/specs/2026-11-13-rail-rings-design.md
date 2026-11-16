# Edge rail with rings: design

Date: 2026-11-13. Branch `feat/rail-rings`. Supersedes the resting tab and the floating capsule rail in
`2026-11-10-edge-rail-design.md` (steps 2 and the tab slope); the card, label, drag and placement rules there still hold
unless this document changes them.

Prototype Isaac approved (final state): `.superpowers/brainstorm/52726-1794603483/content/rail-hover-v3.html`
(git-ignored scratch; the numbers below are copied from it).

## Intent

Isaac's MacBook Pro has a native Dynamic Island, so Island lives as a rail on the screen edge. The resting tab (5 pt,
nothing on it) tells him nothing. He wants the rail at rest to be a glance: the first three tools as progress rings,
like the reference image he shared (a black rail melting out of the screen edge with stacked rings, icon inside, value
underneath). Pointing at it opens the full tool bar in place.

Success: at a glance, without hovering, he can read how far the song is, how long until the next call, and how long
until the next screen break. Hovering exposes every tool without the rail jumping or moving.

## Goals

- At rest: a slim black rail flush with the screen edge, its ends curving out of the edge in one smooth S, holding three
  rings: Now Playing, Calendar (next call), Breaks.
- On pointer enter: the same rail grows downward; the rings stay where they are; the other tools appear below them.
- Clicking a ring or a tool opens that tool's card, as tools do today.
- The rail still drags to another height or the other edge (from the rest rail instead of the tab).

## Non-goals

- No change to the cards, the capture menu, Settings, or the menu bar live activity items.
- No change to the top island on displays without a native island.
- No new data sources: the rings read state Island already has.

## Anti-goals (would make this a failure even if it works)

- The rail jumps, slides in from off screen, or moves its rings when it opens. It grows from where it is.
- The rail at rest is wider than 36 pt or the curve has a visible corner or kink.
- Text squeezed into the ring or under 9 pt.

## Geometry (Isaac, from the prototype)

All in points, right edge; the left edge mirrors about the window's vertical center line, as today.

- **Width 36**, flush with the screen edge (no 8 pt inset, no gap). Isaac: "slim it down by 25%" from 48.
- **Shoulders** (top and bottom ends): each 36 across and 54 along the edge, one cubic S with a vertical tangent at both
  ends. Top, in a 36 x 54 box with the edge at x = 36: from (36, 0), control points (36, 34.5) and (0, 30), to (0, 54).
  Bottom is the top flipped vertically: from (0, 0), control points (0, 24) and (36, 19.5), to (36, 54). Isaac: the
  earlier two circular arcs were "a little too aggressive"; this is the "better" one. The scoop out of the edge is the
  longer handle (34.5 against 24).
- **Rest body** (between the shoulders): 136 tall. Three ring rows, each 48: ring top 2 below the body top, rows at
  2, 50, 98. The rail hugs the last label: about 2 pt below it, matching the 2 above the first ring (Isaac: "reduce
  this whitespace and hug icons").
- **Ring**: 24 across, track 2.5 wide at #2C2C2E, progress 2.5 wide with round caps, starting at 12 o'clock, clockwise.
  Icon inside, filled SF Symbol at 10 pt, white. Value underneath, 5 below the ring, 9.5 pt semibold white, tabular
  figures.
- **Open body**: 362 tall: the three ring rows, then a 1 pt divider 14 wide (#3A3A3C) at 140, then one 36 pt row per
  remaining tool from 146, icons 16 pt white.
- Total at rest 54 + 136 + 54 = 244; open 54 + 362 + 54 = 470 (with all six other tools; fewer tools, shorter).

## The rings

| Ring | Tool | Icon | Progress | Value |
|---|---|---|---|---|
| Music | `.media` (Now Playing) | `music.note` | elapsed / duration | time left in the track, `1:42` |
| Call | `.calendar` | `video.fill` | how far through the hour before the next event that has a meeting link | time until it starts, `12m`, `1h` |
| Break | `.breaks` | `cup.and.heat.waves.fill` (`IslandSymbols.screenBreak`) | focus seconds / interval | time until the break, `7m` |

Ring colors: music #FF375F, call #30D158, break #FFD60A (the prototype's).

Claude's calls on the rings (builder check, 2026-11-13):

- **Every ring fills as time passes**, so a fuller ring always means "sooner". The call ring is empty an hour or more
  before the call and full as it starts (the prototype's 20% at `12m` was a placeholder).
- **Which call**: the first event today, or under way, that is a real call by the rule breaks already use
  (`EventPicker.callInProgress`: a meeting link, other attendees, accepted, not declined, 4 hours or shorter), so a
  focus block with a link never outranks a call (final review, 2026-11-16). A call already under way shows a full ring
  and `now` until it ends.
- **Values fit 36 pt**: under an hour, music shows `m:ss` and the others `Nm`; an hour or more is whole hours, `1h`,
  `2h`, for every ring. Nothing longer than five characters.

A ring whose tool is switched off in General, Features is left out and the rail is one row shorter.

**Rings not in use are hidden (Isaac 2026-11-13: "hide the ring if not in use, not dim")**: a ring shows only while
its tool has something live, and the rest rail is one 48 pt row shorter for each hidden ring; the change in height
animates with the same springs as opening and closing. Nothing is ever drawn dimmed. Claude's calls on "in use":
music, a track is playing (paused or no player hides it; a live stream with no duration shows a full ring and a dash);
call, `EventPicker.next` has an event (none left today hides it); break, breaks are on (switched off or done for the
day hides it; any pause keeps it, undimmed, with the clock where it stopped; the pre-break countdown and an ongoing
break show a full ring and `now`).

Claude's calls on the hidden rings' tools: the open rail still reaches every enabled tool, so a hidden ring's tool
appears as a plain 36 pt icon row at the top of the tools below the divider, in ring order (Now Playing, Calendar,
Breaks), before Timer. With all three rings hidden, the rest rail is the two shoulders around a 24 pt body with nothing
in it, so there is always something to point at and drag.

## Behavior

- **Order of tools**: media, calendar, breaks (the rings), then timer, agents, tray, clipboard, capture, settings.
  `EdgeRailTool.allCases` changes order; Settings stays last.
- **Open**: the pointer resting on the rest rail for `hoverDelay` (0.15 s) opens it, as the hot zone does today. The
  rest rail itself is the hot zone. The body grows downward with a spring (about 3% overshoot, settled by 0.52 s); the
  divider and tools sharpen in, staggered 0.03 s, once the shape is mostly there.
- **Close**: `closeDelay` (0.3 s) after the pointer leaves the rail, label or card, the tools fade out first (0.12 s),
  then the body shrinks with no overshoot (0.38 s).
- **No room below (Isaac 2026-11-13: "Limit how low it rests")**: the rail always opens downward and its rings never
  move. Its rest position is clamped so the open rail (with every enabled tool, its tallest form) fits 12 pt above the visible
  frame's bottom; a drop lower lands at the lowest allowed place, and a saved anchor below it is read as that place.
- **Anchor meaning**: `island.edgeAnchors` keeps its stored fraction; it now places the rest rail's vertical center
  (Claude's call), clamped as above and 12 pt from the top.
- **Label**: the yellow name label beside the hovered row, as today, centered on the row (ring rows included).
- **Card**: clicking a row opens its card beside the rail, top 8 above the row, as today.
- **Drag (Isaac 2026-11-13: "Hold, then drag")**: the existing press model (`EdgeTabPress`) unchanged: hold about
  0.25 s to lift, then move; moving before the lift does nothing. It now starts on the rest rail instead of the tab. A
  quick click on a ring opens its card; a click elsewhere on the rest rail opens the rail. The floating drag copy draws
  the rest rail.
- **Reduce Motion**: no spring and no growth animation; the open rail fades in at full size.
- **Hidden** (Hide Island): the whole rail fades out, as the tab does today.
- **Outline**: a hairline along the curved and outer edges so the rail is findable on a dark wallpaper: 12% white,
  50% with Increase Contrast. (Claude's call; the reference has none.)

## Constraints

- IslandCore stays pure and Swift Testing covered: the geometry (`EdgeRailMetrics`) and the ring values
  (`EdgeRailRing`, new) are tested there; the app draws them.
- 962 tests pass today; every existing test changes only where it encodes the old tab or rail frames.
- Debug routes keep working: `island://debug?rail=open|card|close|place`.
- Install with `bash scripts/install.sh`; verify by crop screenshots only, never by moving the pointer.

## Left to the builder

- How the S curve is built in `Path` (one cubic each end, exactly the control points above).
- How the ring values refresh (once a second is enough; media already ticks).
- Accessibility labels for the rings ("Now Playing, 1:42 left").
