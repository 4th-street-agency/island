# Tray stacks and multi-select

Date: 2026-10-05. Status: draft for Isaac's review.

## Why

Isaac often takes a group of related screenshots (a bug, a walkthrough) and needs to copy or drag them all at once
into another app. Today the tray copies and drags one item at a time, and the panel closes as soon as the pointer
leaves it. Two features fix that: stacks group related screenshots on their own, and multi-select covers any
grouping stacks get wrong.

## What Isaac decided (2026-10-05)

- Stacks and tray multi-select, with the panel kept open while selecting. (Not now: dragging a stack from the capture
  card, capture sessions, combining a stack into one file, multi-select in the Clipboard tab.)
- A stack is screenshots taken no more than 2 minutes apart.
- A stack's card reads "4 captures".
- The design and the mockup at the end, approved.

## Stacks

- **Screenshots**: tray items of kind image whose name starts with "Island Capture" (Island's captures and their
  edited copies) or that `ScreenshotFiles.isScreenshot(filename:)` accepts (macOS screenshots and their edited
  copies). Files, links, text and other images never stack.
- **Grouping**: walking the tray from newest to oldest, a screenshot joins the stack of the one before it when that
  one is also a screenshot and the two were added no more than 120 seconds apart. Any other item, or a longer gap,
  starts a new group. Two or more screenshots make a stack; a lone screenshot stays a normal card. The gap is measured
  between neighbours, so a run of screenshots each 1 minute apart is one stack however long it runs.
- Grouping is computed from the tray's items and their `addedAt` each time; nothing is stored. Removing an item
  regroups what is left; the tray's 60 item limit is unchanged and counts each screenshot.
- **The stack card**: the newest screenshot's thumbnail on top, the next two fanned behind it (rotated about -7° and
  5°), a count badge at the top right, and the label "N captures".
- **Opening a stack**: a click on the stack card opens it in place: a small "N captures" pill with a chevron, then
  its screenshots as normal cards. A click on the pill closes it. Open stacks close again when the panel closes.
- **Using a stack**: dragging the stack card drags every screenshot in it; its right-click menu has Copy (all), Open
  (opens the stack), and Remove from Tray (all). Inside an open stack each card works as any card does.

## Multi-select

- **Selecting** (in the Tray tab):
  - A click on a card selects just that card; a click on empty space clears the selection.
  - ⌘-click adds or removes a card; Shift-click selects the run from the last clicked card to this one, in the order
    shown.
  - ⌘A selects every item in the tray; Escape clears the selection (a second Escape closes the panel).
  - A stack card stands for its screenshots: selecting it selects all of them. A collapsed stack whose screenshots are
    partly selected shows a dash instead of the check mark.
  - Double-click still opens an item, as today.
  - ⌘A, ⌘C and Escape work when the panel has the keyboard (opened by a click); the bar's buttons always work.
- **Look**: selected cards get a 2 pt accent outline, a lighter fill and a check mark at the top left. While anything
  is selected, a bar sits above the cards: "N selected" (the number of items, a stack counting each of its
  screenshots), then Copy, Remove and Done.
- **Copy** (the bar's button or ⌘C) puts every selected item on the general pasteboard as separate items, in the order
  shown: files and images as file URLs, links as URLs, text as strings. Clipboard history records it as it records any
  copy. The selection stays.
- **Remove** takes every selected item out of the tray (a referenced screenshot's file stays where it is, as today).
- **Done** clears the selection.
- **Dragging**: dragging a selected card drags every selected item in one drag; dragging an unselected card drags just
  it (or, for a stack card, its screenshots). The drag image is up to three thumbnails stacked with a count badge when
  more than one item moves. A drop in another app clears the selection and closes the panel.
- Drags that start in the tray never open the drop zone, and dropping them back on the island adds nothing.

## The panel stays open

While the Tray tab has a selection, the panel does not close when the pointer leaves it. It closes on a drop in
another app, Done followed by the pointer leaving, Escape twice, a click outside the island, or switching tabs
(which also clears the selection).

## Architecture

### IslandCore (pure, tested)

| Unit | Responsibility |
|---|---|
| `TrayStacks` | Whether an item is a screenshot; grouping the tray's items into entries (`single` or `stack`) with the 120 s gap |
| `TraySelection` | The selected ids, the anchor for Shift; click, ⌘-click, Shift-click, select all, clear; a stack entry standing for its members; whether an entry is fully, partly or not selected; the count; the drag set for a card |
| `IslandStateMachine` | A `holdsOpen` flag: while set, the pointer leaving does not close the panel |

### Island app

| Unit | Responsibility |
|---|---|
| `TrayFeature` | The selection and open stacks; copy of many items; remove of many; `holdsOpen` kept in step with the selection |
| `TrayViews` | Stack cards, open stacks, selection look, the selection bar, click handling |
| `TrayDragSource` | An AppKit view that starts one drag session with every item's file, URL or text, and the stacked drag image |
| `DragWatcher` and the window controller | Ignore drags that start in the tray; close the panel after a drop in another app |

## Errors and edge cases

- A selected item that leaves the tray (removed, or pushed out by the 60 item limit) leaves the selection.
- An item whose file is missing is skipped when copying or dragging; if nothing is left, nothing happens.
- A stack of screenshots whose files are all missing shows placeholders, as single cards do today.

## Testing and verification

- IslandCore tests first: the screenshot rule, grouping (gaps of exactly 120 s and 121 s, an item between
  screenshots, lone screenshots, a long chain), every selection rule, the stack standing for its members, partial
  selection, the count, the drag set, and `holdsOpen` keeping the panel open on pointer exit.
- On screen: a stack of captures taken with `island://debug?capture=rect...` in a row, crops of the tray with stacks
  and a selection, and a multi-item Copy checked with `osascript -e 'clipboard info'` (one file URL per item).
- Isaac's hands-on pass: ⌘-click and Shift-click, dragging several items into Slack or Finder, the panel staying open.

## Mockup

![The tray with a stack and a selection](2026-10-05-tray-stacks.png)
