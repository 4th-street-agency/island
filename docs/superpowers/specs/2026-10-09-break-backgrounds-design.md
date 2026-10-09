# Break backgrounds: engraved landscapes

Date: 2026-10-09. Status: draft for Isaac's review.

## Why

The break screen is a blurred, 68% black wash over the desktop. Isaac wants it to be somewhere worth looking at:
original landscapes in an engraved banknote style that change from break to break. They are all distant views, which
fits what an eye break asks for ("Look at something far away").

## What Isaac decided (2026-10-09)

- Colour direction B: blue ink on cream with one warm accent on the focal point, like the orange roofs of the Kotor
  harbour and the lit dome over Athens in his examples.
- The twelve subjects proposed (below).
- Image generation spend is capped at $5 in total.
- The images are written from text prompts only. Isaac's reference images are never uploaded or committed; they guided
  the written style description and nothing else.
- Backgrounds ship before the music muffle (its own spec, 2026-10-09-break-muffle-design.md).

## Scope

In: twelve generated images; bundling them in the app; showing one per break on every display under frosted glass content and a
slow drift; the rotation; a setting to choose the landscapes or the dimmed desktop; the Settings preview; a debug
route.

Out: images per time of day or season, downloading more images, user-supplied images, captions.

## The art

### Style, written once and used in every prompt

A fine line engraving in the manner of a banknote vignette: the sky filled with guilloche, fine interlaced wave lines;
land, water and buildings drawn with parallel and cross-hatched engraved lines, no flat fills. Ink: deep ultramarine
and Prussian blue on a warm cream paper ground. One warm accent, terracotta or soft amber, used only on the focal
element (roofs, a sunlit face of rock, a lantern, a sail) and covering no more than about a tenth of the image. Calm,
wide, distant, with a far horizon. No text, numbers, signatures, borders, frames, vignette corners or watermarks. No
recognisable people; a figure, if any, is small, distant and seen from behind or the side.

Composition rule for every image: the middle band of the frame (where the countdown sits) is calm: sky, water or
distant hills, with no dense detail or strong accent.

### Subjects, in rotation order before shuffling

| # | Slug | Subject |
|---|---|---|
| 1 | alps-lake | A still mountain lake in the Alps, a small wooden boathouse, peaks beyond |
| 2 | kotor-harbour | A small Adriatic harbour town of stone houses below steep mountains, a moored boat |
| 3 | fuji-pagoda | Mount Fuji beyond a five-storey pagoda among cherry trees |
| 4 | big-sur | The Big Sur coastline, a concrete arch bridge, the Pacific to the horizon |
| 5 | lofoten | Lofoten fjords, red-roofed fishing cabins on stilts, sheer peaks |
| 6 | dolomites | The Dolomites at dawn, jagged towers above a green alpine meadow and a hut |
| 7 | patagonia | Patagonian granite spires above a glacial lake and windswept grass |
| 8 | ha-long-bay | Limestone islands rising from Ha Long Bay, one junk boat with a sail |
| 9 | highlands | The Scottish Highlands, a long glen, a single stone cottage, low cloud |
| 10 | desert-rider | A wide high desert of sagebrush and distant mesas, a lone rider far off |
| 11 | santorini | The Santorini caldera, white cliff-top houses, the sea far below |
| 12 | iceland-falls | An Icelandic waterfall falling into a wide valley, a river to the sea |

The accent goes on: boathouse roof (1), roofs (2), pagoda (3), the bridge in low sun (4), cabins (5), the peaks' sunlit
faces (6), the spires' sunlit faces (7), the sail (8), the cottage door and window light (9), the far sunset band (10),
a domed roof (11), the sunlit valley floor (12).

### How the images are made

1. Three drafts with the standard model at 16:9, 1K (about $0.04 each): kotor-harbour, fuji-pagoda, desert-rider.
   Isaac picks or adjusts the direction before any final.
2. Twelve finals with Nano Banana Pro at 16:9, 4K.
3. A contact sheet of the twelve for Isaac's approval; a subject he rejects is regenerated once, within the cap.
4. Every call is logged with its model, size and price in `Resources/BreakArt/GENERATION.md`, and generation stops
   before any call that would take the total past $5. Pro's 4K price is read from the first call's billing and the
   remaining budget recomputed from it.

The prompts (style plus subject) are kept in `GENERATION.md` so any image can be regenerated the same way.

### In the app

- Each final is converted to HEIC at 3840 by 2160 (about 1 MB) and committed as `Resources/BreakArt/<slug>.heic`.
  `scripts/build-app.sh` copies the folder into the bundle. The DMG grows from 4.8 MB to about 17 MB.
- `scripts/check-shared-assets.sh` gains the same rule videos have: an image in the bundle must be one of the committed
  files in `Resources/BreakArt` or the app icon.

## The break screen

- With "Landscapes" chosen, each display shows, from back to front (glass A, Isaac 2026-10-09):
  1. the image, filling the display (aspect fill, centred), at full brightness: no dark wash;
  2. the message, countdown, progress bar and buttons on a card of light frosted glass (the image blurred, under
     cream #FAF5E8 at 62%, a thin white edge, 28 pt corners), and the clock on a small pill of the same glass;
  3. all of that text, the bar, the ring and the button pills in deep ink blue (#17264D) instead of white.
- The blur and the 68% wash are not drawn under an image.
- Drift: the image scales from 100% to 103% about its centre, linearly over the break's length. With Reduce Motion on,
  it stays still.
- Every display shows the same image during a break. The window fade in and out is unchanged.
- An image that fails to load falls back to the dimmed desktop for that break.

## Rotation

- `BreakArtRotation` (IslandCore) holds a shuffled queue of the twelve slugs. Each break takes the next; when the
  queue runs out, a new shuffle starts and never begins with the image just shown.
- The queue is saved (`breaks.art.queue`, stored state on the Breaks page), so the order carries across launches.
- A practice break from Settings takes the next image like any other break.
- A slug in the queue that is no longer in the catalog is skipped.
- `peek()` returns the image the next break will show without taking it (for the Settings preview).

## Settings

- Breaks page: "Break background", a picker with "Landscapes" (default) and "Dimmed desktop" (`breaks.background`).
- The Breaks page preview draws the image the next break will show, with the same glass.

## Debug

`island://debug?breaks=now&art=<slug>` starts a practice break on that image; `art=next` uses the rotation.

## Architecture

| Unit | Where | Responsibility |
|---|---|---|
| `BreakArt` | IslandCore | The catalog: slugs in order, the file name for each |
| `BreakArtRotation` | IslandCore | The shuffled queue, `next()` and `peek()`, saving and restoring, skipping unknown slugs |
| `BreakBackground` | IslandCore | The setting's cases; the glass tint, the ink and the ink's contrast on glass (in `BreakArt`) |
| `BreakArtView` | Island | The image layer with the drift, and the glass card and pill behind the content |
| `BreakScreen` changes | Island | Image or blur per the setting; the slug chosen once per break, shared by every display |

## Testing and verification

- IslandCore tests first: the catalog has twelve unique slugs with files named after them; the rotation shows all
  twelve before any repeats, `peek()` matches the following `next()`, never repeats across a reshuffle boundary, survives a save and restore, and skips an
  unknown slug; the setting's default.
- A script measures, for each image, the darkest part of the blurred image behind the card and the ink's contrast on
  the glass there; every image must reach 4.5:1.
- On screen: a break on the MacBook display and the Studio Display through the debug route, cropped; the Settings
  preview cropped.
- The DMG's size and `check-shared-assets.sh` exit 0 are recorded at packaging.
