# Break Backgrounds Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Twelve generated engraved landscapes, one per break, shown on every display behind the break screen's content, with a setting to keep the dimmed desktop instead.

**Architecture:** IslandCore holds the catalog, the shuffled rotation and the setting (pure, tested). A small tool set under `scripts/break-art/` generates the art within a hard $5 cap, measures how much scrim each image needs behind the countdown, and converts finals to HEIC in `Resources/BreakArt`. The app picks a slug when a break shows, and `BreakScreenView` draws the image, the scrim and the drift behind the existing content.

**Tech Stack:** Swift 6.4 toolchain in Swift 5 mode, SwiftUI and AppKit, Swift Testing, ImageIO; Python 3 stdlib for the generation tool; the nano-banana skill's `generate.py` (Gemini image API); `sips` for HEIC.

**Spec:** `docs/superpowers/specs/2026-10-09-break-backgrounds-design.md`

## Global Constraints

- macOS 15 or later (`LSMinimumSystemVersion` 15.0). No new dependencies.
- Copy never uses em dashes or en dashes.
- Image generation spend is capped at $5.00 in total, enforced in code before every call.
- Prompts are text only. Isaac's reference images are never uploaded (`--ref` is never passed) and never committed.
- Only Island's own generated images ship: an image in the bundle must be a committed file in `Resources/BreakArt`.
- Twelve slugs, in this order: alps-lake, kotor-harbour, fuji-pagoda, big-sur, lofoten, dolomites, patagonia,
  ha-long-bay, highlands, desert-rider, santorini, iceland-falls.
- Finals are HEIC, 3840 by 2160, at `Resources/BreakArt/<slug>.heic`.
- Scrim: 25% black at the edges; behind the centre content, the image's measured value (never under 45%, never over
  75%). Drift 100% to 103% over the break, none with Reduce Motion.
- Text over the art meets 4.5:1 contrast for white text behind the countdown, measured, not assumed.
- Settings: Breaks page, "Break background", "Landscapes" (default) or "Dimmed desktop".
- The originals Gemini returns are never committed (they live in the git-ignored `art-originals/`).

## Rulings made while planning (the spec was amended to match on 2026-10-09)

- Debug route: the spec's `breaks=start&art=<slug>` becomes `breaks=now&art=<slug>`, since `breaks=now` is the
  existing practice-break route. `art=next` uses the rotation.
- Contrast: a fixed 45% centre scrim cannot give white text 4.5:1 over a cream sky (cream is about 80% luminance, which
  needs about 77%). So each image gets its own measured centre scrim, floored at 45% and capped at 75%. An image
  needing more than 75% is regenerated with a darker centre band, within the budget. Task 3 shows Isaac these numbers
  on the drafts before any final is made.

## Review Focus

1. A display that is not 16:9 (the MacBook's 1.54:1, an ultrawide): aspect fill crops the sides or top; the accent
   must stay visible. Pinned in Task 7 (crop on the MacBook display, check the focal accent is in frame).
2. Two breaks back to back, the second starting during the first's fade out: each takes its own image and the second
   does not show the first's. Pinned in Task 5 (two debug breaks 2 s apart, crops of both).
3. A saved queue from an older build (slugs renamed or removed, or garbage text): the rotation recovers without a
   crash or an empty background. Pinned in Task 1 (`restoresFromGarbageAndUnknownSlugs`).
4. Reduce Motion on: no drift. Pinned in Task 1 (`noDriftWithReduceMotion`), since Island never changes Isaac's
   accessibility settings to try it.
5. Memory: a 3840 by 2160 image per break must not pile up across breaks. Pinned in Task 5 (footprint after three
   debug breaks within 40 MB of after one).

---

### Task 1: Catalog, rotation and the setting (IslandCore)

**Files:**
- Create: `Sources/IslandCore/Breaks/BreakArt.swift`
- Modify: `Sources/IslandCore/Settings/PrefKey.swift` (add two keys after `case breaksMessage`)
- Modify: `Sources/IslandCore/Settings/SettingsPage.swift` (placement)
- Test: `Tests/IslandCoreTests/BreakArtTests.swift`, `Tests/IslandCoreTests/SettingsPagesTests.swift`

**Interfaces:**
- Produces: `BreakArtEntry(slug: String, centreScrim: Double)`; `BreakArt.catalog: [BreakArtEntry]`,
  `BreakArt.slugs: [String]`, `BreakArt.entry(_:) -> BreakArtEntry?`, `BreakArt.folder = "BreakArt"`,
  `BreakArt.fileExtension = "heic"`, `BreakArt.edgeScrim = 0.25`, `BreakArt.minimumCentreScrim = 0.45`,
  `BreakArt.maximumCentreScrim = 0.75`, `BreakArt.driftScale(progress:reduceMotion:) -> Double`,
  `BreakArt.radialScrim(centre:) -> Double`;
  `BreakBackground` (`.landscapes`, `.dimmedDesktop`, `title`, `prefDefault`);
  `BreakArtRotation(catalog:stored:)`, `next(using:)`, `peek(using:)`, `stored`;
  `PrefKey.breaksBackground` ("breaks.background", control on Breaks), `PrefKey.breaksArtQueue`
  ("breaks.art.queue", stored on Breaks).

- [ ] **Step 1: Write the failing tests**

`Tests/IslandCoreTests/BreakArtTests.swift`:

```swift
import Foundation
import Testing
@testable import IslandCore

/// A repeatable generator so shuffles can be tested.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct BreakArtTests {
    @Test func theCatalogIsTheTwelveSubjectsInOrder() {
        #expect(BreakArt.slugs == ["alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten", "dolomites",
                                   "patagonia", "ha-long-bay", "highlands", "desert-rider", "santorini", "iceland-falls"])
        #expect(Set(BreakArt.slugs).count == 12)
        for entry in BreakArt.catalog {
            #expect(entry.centreScrim >= BreakArt.minimumCentreScrim && entry.centreScrim <= BreakArt.maximumCentreScrim)
        }
        #expect(BreakArt.entry("lofoten")?.slug == "lofoten")
        #expect(BreakArt.entry("nowhere") == nil)
    }

    @Test func theSettingDefaultsToLandscapes() {
        #expect(BreakBackground.prefDefault == .landscapes)
        #expect(BreakBackground.allCases.map(\.title) == ["Landscapes", "Dimmed desktop"])
        #expect(BreakBackground(rawValue: "dimmedDesktop") == .dimmedDesktop)
        #expect(SettingsPage.placement(of: .breaksBackground) == .control(.breaks))
        #expect(SettingsPage.placement(of: .breaksArtQueue) == .stored(.breaks))
    }

    @Test func noDriftWithReduceMotion() {
        #expect(abs(BreakArt.driftScale(progress: 1, reduceMotion: false) - 1.03) < 1e-9)
        #expect(abs(BreakArt.driftScale(progress: 0.5, reduceMotion: false) - 1.015) < 1e-9)
        #expect(abs(BreakArt.driftScale(progress: 2, reduceMotion: false) - 1.03) < 1e-9)
        #expect(BreakArt.driftScale(progress: 1, reduceMotion: true) == 1)
    }

    /// The radial layer sits on the 25% edge scrim; black layers combine as 1 - (1 - a)(1 - b), so the radial layer
    /// is what brings the centre to the image's measured value.
    @Test func theRadialLayerReachesTheMeasuredCentre() {
        #expect(abs(BreakArt.radialScrim(centre: 0.25)) < 1e-9)
        for centre in [0.45, 0.6, 0.75] {
            let radial = BreakArt.radialScrim(centre: centre)
            #expect(abs(1 - (1 - BreakArt.edgeScrim) * (1 - radial) - centre) < 1e-9)
        }
    }

    @Test func everyImageShowsBeforeAnyRepeats() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 1)
        let first = (0..<12).compactMap { _ in rotation.next(using: &rng) }
        #expect(Set(first) == Set(BreakArt.slugs))
    }

    @Test func aReshuffleNeverRepeatsTheLastImage() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 7)
        var previous: String?
        for _ in 0..<(12 * 40) {
            let slug = rotation.next(using: &rng)
            #expect(slug != nil && slug != previous)
            previous = slug
        }
    }

    @Test func peekShowsTheNextWithoutTakingIt() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 3)
        _ = rotation.next(using: &rng)
        let peeked = rotation.peek(using: &rng)
        #expect(rotation.peek(using: &rng) == peeked)
        #expect(rotation.next(using: &rng) == peeked)
        // Peeking across the end of a pass refills, and the next pass still honours the no-repeat rule.
        var full = BreakArtRotation()
        let pass = (0..<12).compactMap { _ in full.next(using: &rng) }
        let upcoming = full.peek(using: &rng)
        #expect(upcoming != pass.last)
        #expect(full.next(using: &rng) == upcoming)
    }

    @Test func theOrderSurvivesSavingAndRestoring() {
        var rotation = BreakArtRotation()
        var rng = SeededGenerator(state: 11)
        for _ in 0..<5 { _ = rotation.next(using: &rng) }
        var restored = BreakArtRotation(stored: rotation.stored)
        var otherRng = SeededGenerator(state: 99)
        let rest = (0..<7).compactMap { _ in rotation.next(using: &rng) }
        let restoredRest = (0..<7).compactMap { _ in restored.next(using: &otherRng) }
        #expect(rest == restoredRest)
    }

    @Test func restoresFromGarbageAndUnknownSlugs() {
        var rng = SeededGenerator(state: 5)
        var mixed = BreakArtRotation(stored: "ghost|lofoten,ghost,alps-lake,lofoten")
        #expect(mixed.last == nil)
        #expect(mixed.next(using: &rng) == "lofoten")
        #expect(mixed.next(using: &rng) == "alps-lake")
        #expect(BreakArt.slugs.contains(mixed.next(using: &rng) ?? ""))
        for garbage in ["", "|||", ",,,", "not a queue", "|"] {
            var rotation = BreakArtRotation(stored: garbage)
            #expect(BreakArt.slugs.contains(rotation.next(using: &rng) ?? ""))
        }
        var empty = BreakArtRotation(catalog: [], stored: "")
        #expect(empty.next(using: &rng) == nil)
    }
}
```

In `Tests/IslandCoreTests/SettingsPagesTests.swift`, add `.breaksBackground` to the `.breaks:` set in
`eachControlIsOnThePageThatOwnsItsFeature` (after `.breaksMessage`), and `.breaksArtQueue` to the set in
`storedStateHasNoControl` (after `.annotateStyles`).

- [ ] **Step 2: Run the tests to see them fail**

Run: `swift test --filter "BreakArtTests|SettingPageTests" 2>&1 | grep -E "error:|✘" | head`
Expected: compile errors, `cannot find 'BreakArt' in scope` and `type 'PrefKey' has no member 'breaksBackground'`.

- [ ] **Step 3: Implement**

`Sources/IslandCore/Breaks/BreakArt.swift`:

```swift
import Foundation

/// One of Island's engraved landscapes for the break screen (2026-10-09 break backgrounds spec).
public struct BreakArtEntry: Equatable, Sendable {
    public let slug: String
    /// The black scrim behind the centre content that gives white text 4.5:1 on this image, measured by
    /// `scripts/break-art/contrast.swift` (Task 4 writes the measured values).
    public let centreScrim: Double

    public init(slug: String, centreScrim: Double) {
        self.slug = slug
        self.centreScrim = centreScrim
    }
}

public enum BreakArt {
    public static let folder = "BreakArt"
    public static let fileExtension = "heic"
    public static let edgeScrim = 0.25
    public static let minimumCentreScrim = 0.45
    public static let maximumCentreScrim = 0.75
    /// How far the image grows over a break.
    public static let drift = 0.03

    /// In the spec's order. Centre scrims are placeholders until Task 4 measures the finals.
    public static let catalog: [BreakArtEntry] = [
        "alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten", "dolomites", "patagonia", "ha-long-bay",
        "highlands", "desert-rider", "santorini", "iceland-falls",
    ].map { BreakArtEntry(slug: $0, centreScrim: minimumCentreScrim) }

    public static var slugs: [String] { catalog.map(\.slug) }

    public static func entry(_ slug: String) -> BreakArtEntry? { catalog.first { $0.slug == slug } }

    /// The opacity of the radial layer that, over the edge scrim, darkens the centre to `centre`.
    public static func radialScrim(centre: Double) -> Double {
        max(0, 1 - (1 - centre) / (1 - edgeScrim))
    }

    /// The image's scale at `progress` (0 at the break's start, 1 at its end); none with Reduce Motion.
    public static func driftScale(progress: Double, reduceMotion: Bool) -> Double {
        reduceMotion ? 1 : 1 + drift * min(1, max(0, progress))
    }
}

/// What a break screen shows behind its content (`breaks.background`).
public enum BreakBackground: String, CaseIterable, Sendable {
    case landscapes, dimmedDesktop

    public static let prefDefault = BreakBackground.landscapes

    public var title: String {
        switch self {
        case .landscapes: return "Landscapes"
        case .dimmedDesktop: return "Dimmed desktop"
        }
    }
}

/// The order the landscapes show in: a shuffled pass through the catalog, then another that never starts with the
/// image just shown. Saved as "last|queue,in,order" (`breaks.art.queue`).
public struct BreakArtRotation: Equatable, Sendable {
    public let catalog: [String]
    public private(set) var queue: [String]
    public private(set) var last: String?

    public init(catalog: [String] = BreakArt.slugs, stored: String = "") {
        self.catalog = catalog
        let parts = stored.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        let lastPart = parts.first ?? ""
        last = catalog.contains(lastPart) ? lastPart : nil
        var seen = Set<String>()
        let rest = parts.count > 1 ? parts[1] : ""
        queue = rest.split(separator: ",").map(String.init).filter { catalog.contains($0) && seen.insert($0).inserted }
    }

    public var stored: String { (last ?? "") + "|" + queue.joined(separator: ",") }

    public mutating func next<G: RandomNumberGenerator>(using generator: inout G) -> String? {
        refillIfEmpty(using: &generator)
        guard !queue.isEmpty else { return nil }
        let slug = queue.removeFirst()
        last = slug
        return slug
    }

    /// The image `next` will return, without taking it.
    public mutating func peek<G: RandomNumberGenerator>(using generator: inout G) -> String? {
        refillIfEmpty(using: &generator)
        return queue.first
    }

    private mutating func refillIfEmpty<G: RandomNumberGenerator>(using generator: inout G) {
        guard queue.isEmpty, !catalog.isEmpty else { return }
        var fresh = catalog.shuffled(using: &generator)
        if fresh.count > 1, fresh.first == last {
            fresh.swapAt(0, Int.random(in: 1..<fresh.count, using: &generator))
        }
        queue = fresh
    }
}
```

In `PrefKey.swift`, after `case breaksMessage = "breaks.message"`:

```swift
    /// `BreakBackground` raw value (2026-10-09).
    case breaksBackground = "breaks.background"
    /// `BreakArtRotation.stored`.
    case breaksArtQueue = "breaks.art.queue"
```

In `SettingsPage.placement(of:)`, add `.breaksBackground` to the `.control(.breaks)` case list (after `.breaksMessage`)
and `.breaksArtQueue` to the `.stored(.breaks)` case list (after `.breaksStateSavedAt`).

- [ ] **Step 4: Run the tests to see them pass**

Run: `swift test 2>&1 | grep -E "error:|✘|Test run with" | tail -3`
Expected: `✔ Test run with N tests in M suites passed` (585 before this task plus 9).

- [ ] **Step 5: Commit**

```bash
git add Sources/IslandCore Tests/IslandCoreTests
git commit -m "feat(core): the break art catalog, its rotation and the background setting"
```

---

### Task 2: The art tools and bundling

**Files:**
- Create: `scripts/break-art/art.json`, `scripts/break-art/art.py`, `scripts/break-art/contrast.swift`
- Create: `Resources/BreakArt/GENERATION.md` (written by `art.py log`), `Resources/BreakArt/spend.tsv`
- Modify: `.gitignore` (add `art-originals/`), `scripts/build-app.sh` (copy HEIC), `scripts/check-shared-assets.sh`
  (image rule)

**Interfaces:**
- Consumes: the slug order from Task 1 (must match `art.json`).
- Produces: `python3 scripts/break-art/art.py generate <slug> --draft|--final`, `spent`, `log`, `convert <slug> <src>`,
  `selftest`; `swift scripts/break-art/contrast.swift [--self-test] <image>...` printing
  `<name>\t<needed centre scrim>\t<OK|TOO BRIGHT>`.

- [ ] **Step 1: Look up the price**

Search Google's Gemini API pricing page (ai.google.dev/gemini-api/docs/pricing) for the per-image output price of
`gemini-3-pro-image` at 4K and `gemini-2.5-flash-image` at 1K. Record both, with the date and the URL, in the
`PRICES` block of `art.py` below. If a price cannot be found, use the fallback written there (0.24 and 0.039), which
errs high.

- [ ] **Step 2: Write `art.json`**

```json
{
  "style": "A fine line engraving in the manner of a banknote vignette. The sky is filled with guilloche: fine interlaced wave lines. Land, water and buildings are drawn only with parallel and cross-hatched engraved lines, never flat fills. Ink is deep ultramarine and Prussian blue on a warm cream paper ground. One warm accent, terracotta or soft amber, appears only on the focal element named below and covers no more than about a tenth of the image. Calm, wide and distant, with a far horizon. The middle band of the frame is calm sky, water or distant hills, with no dense detail and no accent colour. No text, numbers, signatures, borders, frames, vignette corners or watermarks. No recognisable people; any figure is small, distant and seen from behind or the side.",
  "subjects": [
    {"slug": "alps-lake", "subject": "A still mountain lake in the Alps, a small wooden boathouse on the shore, peaks beyond", "accent": "the boathouse roof"},
    {"slug": "kotor-harbour", "subject": "A small Adriatic harbour town of stone houses below steep mountains, a wooden boat moored in the foreground", "accent": "the terracotta roofs"},
    {"slug": "fuji-pagoda", "subject": "Mount Fuji in the distance beyond a five storey pagoda among cherry trees", "accent": "the pagoda"},
    {"slug": "big-sur", "subject": "The Big Sur coastline, a concrete arch bridge over a canyon, the Pacific to the horizon", "accent": "the bridge lit by low sun"},
    {"slug": "lofoten", "subject": "Lofoten fjords, fishing cabins on stilts at the water's edge, sheer peaks", "accent": "the cabins"},
    {"slug": "dolomites", "subject": "The Dolomites at dawn, jagged rock towers above a green alpine meadow with a small hut", "accent": "the sunlit faces of the peaks"},
    {"slug": "patagonia", "subject": "Patagonian granite spires above a glacial lake and windswept grass", "accent": "the sunlit faces of the spires"},
    {"slug": "ha-long-bay", "subject": "Limestone islands rising from Ha Long Bay, a single junk boat with a sail", "accent": "the sail"},
    {"slug": "highlands", "subject": "The Scottish Highlands, a long glen, a single stone cottage, low cloud on the hills", "accent": "the cottage door and window light"},
    {"slug": "desert-rider", "subject": "A wide high desert of sagebrush and distant mesas, a lone rider on horseback far off", "accent": "a thin band of sunset on the horizon"},
    {"slug": "santorini", "subject": "The Santorini caldera, white cliff top houses, the sea far below", "accent": "one domed roof"},
    {"slug": "iceland-falls", "subject": "An Icelandic waterfall falling into a wide valley, a river winding to the sea", "accent": "the sunlit valley floor"}
  ]
}
```

- [ ] **Step 3: Write `art.py`**

```python
#!/usr/bin/env python3
"""Island's break art: prompts, capped generation, the spend log, HEIC conversion.

Usage:
  art.py generate <slug> --draft|--final [--darker]
  art.py spent
  art.py log
  art.py convert <slug> <source image>
  art.py selftest
"""
import csv, datetime, json, os, subprocess, sys, tempfile

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
ART = json.load(open(os.path.join(ROOT, "scripts/break-art/art.json")))
SPEND = os.path.join(ROOT, "Resources/BreakArt/spend.tsv")
GENERATOR = os.path.expanduser("~/.claude/skills/nano-banana/scripts/generate.py")
CAP_USD = 5.00
# PRICES: per image, from <URL> on <date>. Fallbacks err high.
PRICES = {"draft": 0.039, "final": 0.24}
FIELDS = ["date", "slug", "kind", "model", "size", "usd", "file"]


def subject(slug):
    for item in ART["subjects"]:
        if item["slug"] == slug:
            return item
    sys.exit(f"unknown slug: {slug}")


def prompt(slug, darker=False):
    item = subject(slug)
    text = f"{item['subject']}. The warm accent is on {item['accent']}. {ART['style']}"
    if darker:
        text += " The sky and the middle band are deeper: denser guilloche in darker blue ink, so white text reads over it."
    return text


def rows(path=SPEND):
    if not os.path.exists(path):
        return []
    with open(path) as handle:
        return list(csv.DictReader(handle, delimiter="\t"))


def spent(path=SPEND):
    return round(sum(float(row["usd"]) for row in rows(path)), 3)


def allowed(kind, path=SPEND):
    return spent(path) + PRICES[kind] <= CAP_USD + 1e-9


def record(row, path=SPEND):
    new = not os.path.exists(path)
    with open(path, "a", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=FIELDS, delimiter="\t")
        if new:
            writer.writeheader()
        writer.writerow(row)


def generate(slug, kind, darker=False):
    if not allowed(kind):
        sys.exit(f"refused: ${spent():.2f} spent, a {kind} costs ${PRICES[kind]:.3f}, the cap is ${CAP_USD:.2f}")
    size = "1K" if kind == "draft" else "4K"
    out = os.path.join(ROOT, "art-originals", kind)
    command = ["python3", GENERATOR, "--prompt", prompt(slug, darker), "--aspect-ratio", "16:9", "--size", size,
               "--output-dir", out, "--name", slug]
    if kind == "final":
        command.append("--pro")
    result = subprocess.run(command, capture_output=True, text=True)
    if result.returncode != 0:
        sys.exit(f"generation failed, nothing recorded:\n{result.stderr}")
    path = result.stdout.strip().splitlines()[-1]
    record({"date": datetime.datetime.now().isoformat(timespec="seconds"), "slug": slug, "kind": kind,
            "model": "gemini-3-pro-image" if kind == "final" else "gemini-2.5-flash-image", "size": size,
            "usd": f"{PRICES[kind]:.3f}", "file": os.path.relpath(path, ROOT)})
    print(path)
    print(f"spent ${spent():.2f} of ${CAP_USD:.2f}", file=sys.stderr)


def log():
    lines = ["# Break art generation log", "",
             "Island's own images, generated from text prompts only (no reference images). Style, then each subject:", "",
             "## Style", "", ART["style"], "", "## Subjects", ""]
    for item in ART["subjects"]:
        lines.append(f"- **{item['slug']}**: {item['subject']}. Accent: {item['accent']}.")
    lines += ["", "## Calls", "", "| Date | Slug | Kind | Model | Size | USD |", "|---|---|---|---|---|---|"]
    for row in rows():
        lines.append(f"| {row['date']} | {row['slug']} | {row['kind']} | {row['model']} | {row['size']} | {row['usd']} |")
    lines += ["", f"Total: ${spent():.2f} of the ${CAP_USD:.2f} cap.", ""]
    with open(os.path.join(ROOT, "Resources/BreakArt/GENERATION.md"), "w") as handle:
        handle.write("\n".join(lines))


def convert(slug, source):
    subject(slug)
    size = subprocess.run(["sips", "-g", "pixelWidth", "-g", "pixelHeight", source], capture_output=True, text=True).stdout
    width = int(size.split("pixelWidth:")[1].split()[0])
    height = int(size.split("pixelHeight:")[1].split()[0])
    # Crop to exactly 16:9 about the centre, then scale to 3840 by 2160.
    if width * 9 > height * 16:
        crop_w, crop_h = height * 16 // 9, height
    else:
        crop_w, crop_h = width, width * 9 // 16
    target = os.path.join(ROOT, "Resources/BreakArt", f"{slug}.heic")
    with tempfile.TemporaryDirectory() as tmp:
        cropped = os.path.join(tmp, "cropped.png")
        subprocess.run(["sips", "--cropToHeightWidth", str(crop_h), str(crop_w), source, "--out", cropped],
                       check=True, capture_output=True)
        subprocess.run(["sips", "-s", "format", "heic", "-s", "formatOptions", "70", "--resampleHeightWidth", "2160",
                        "3840", cropped, "--out", target], check=True, capture_output=True)
    print(target)


def selftest():
    with tempfile.TemporaryDirectory() as tmp:
        path = os.path.join(tmp, "spend.tsv")
        assert spent(path) == 0 and allowed("final", path)
        for _ in range(int(CAP_USD // PRICES["final"])):
            record({"date": "t", "slug": "s", "kind": "final", "model": "m", "size": "4K",
                    "usd": f"{PRICES['final']:.3f}", "file": "f"}, path)
        assert not allowed("final", path), "a final past the cap must be refused"
        assert spent(path) <= CAP_USD
    assert prompt("lofoten").startswith("Lofoten fjords")
    assert "deeper" in prompt("lofoten", darker=True)
    assert [s["slug"] for s in ART["subjects"]] == ["alps-lake", "kotor-harbour", "fuji-pagoda", "big-sur", "lofoten",
        "dolomites", "patagonia", "ha-long-bay", "highlands", "desert-rider", "santorini", "iceland-falls"]
    print("selftest passed")


if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        sys.exit(__doc__)
    if args[0] == "generate":
        generate(args[1], "final" if "--final" in args else "draft", darker="--darker" in args)
    elif args[0] == "spent":
        print(f"${spent():.2f} of ${CAP_USD:.2f}")
    elif args[0] == "log":
        log()
    elif args[0] == "convert":
        convert(args[1], args[2])
    elif args[0] == "selftest":
        selftest()
    else:
        sys.exit(__doc__)
```

Replace `<URL>` and `<date>` in the `PRICES` comment with what Step 1 found, and the two numbers if they differ.

- [ ] **Step 4: Write `contrast.swift`**

```swift
// Measures how much black scrim each image needs behind the break screen's centre content for white text at 4.5:1.
// Usage: swift scripts/break-art/contrast.swift [--self-test] <image>...
import CoreGraphics
import Foundation
import ImageIO

let floorScrim = 0.45, capScrim = 0.75
/// White text at 4.5:1 needs the background's relative luminance at or under (1.05 / 4.5) - 0.05.
let maxLuminance = 1.05 / 4.5 - 0.05

func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

/// The 95th percentile luminance of the centre region (the middle 50% of the width, 40% of the height), read from
/// a 480 by 270 copy of the image.
func centreLuminance(_ image: CGImage) -> Double {
    let w = 480, h = 270
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    let context = CGContext(data: &pixels, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.interpolationQuality = .high
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    var values: [Double] = []
    for y in Int(Double(h) * 0.3)..<Int(Double(h) * 0.7) {
        for x in Int(Double(w) * 0.25)..<Int(Double(w) * 0.75) {
            let i = (y * w + x) * 4
            let r = linear(Double(pixels[i]) / 255), g = linear(Double(pixels[i + 1]) / 255), b = linear(Double(pixels[i + 2]) / 255)
            values.append(0.2126 * r + 0.7152 * g + 0.0722 * b)
        }
    }
    values.sort()
    return values[Int(Double(values.count - 1) * 0.95)]
}

/// The scrim needed, floored at 45%; over 75% means the image is too bright to use.
func neededScrim(_ luminance: Double) -> Double {
    guard luminance > maxLuminance else { return floorScrim }
    return max(floorScrim, 1 - maxLuminance / luminance)
}

func solid(_ value: UInt8) -> CGImage {
    var pixels = [UInt8](repeating: value, count: 64 * 36 * 4)
    for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
    let context = CGContext(data: &pixels, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 64 * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    return context.makeImage()!
}

let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--self-test" {
    precondition(neededScrim(centreLuminance(solid(0))) == floorScrim, "black needs only the floor")
    precondition(neededScrim(centreLuminance(solid(255))) > capScrim, "white is too bright")
    let cream = neededScrim(centreLuminance(solid(235)))
    precondition(cream > 0.7 && cream < 0.8, "cream needs about 77%, got \(cream)")
    print("self-test passed")
    exit(0)
}
var failed = false
for path in args {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
        print("\(path)\tunreadable"); failed = true; continue
    }
    let needed = neededScrim(centreLuminance(image))
    let ok = needed <= capScrim
    if !ok { failed = true }
    let name = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("\(name)\t\(String(format: "%.2f", needed))\t\(ok ? "OK" : "TOO BRIGHT")")
}
exit(failed ? 1 : 0)
```

- [ ] **Step 5: Bundling and the asset guard**

`.gitignore`: add a line `art-originals/`.

`scripts/build-app.sh`, after the `cp -R Resources/AccessoryVideos ...` line:

```bash
# Island's own break landscapes (HEIC only: the generation log and spend sheet stay in the repo).
mkdir -p "$APP/Contents/Resources/BreakArt"
find Resources/BreakArt -maxdepth 1 -name '*.heic' -exec cp {} "$APP/Contents/Resources/BreakArt/" \;
```

`scripts/check-shared-assets.sh`: after the `OWN_HASHES=...` line add

```bash
OWN_IMAGE_HASHES="$(git ls-files -z Resources/BreakArt | xargs -0 shasum -a 256 | awk '{print $1}')"
```

and inside the `case "$file" in` block, after the video case:

```bash
    *.heic|*.png|*.jpg|*.jpeg|*.webp|*.tiff)
      if ! grep -qx "$hash" <<<"$OWN_IMAGE_HASHES"; then
        echo "error: image that is not one of Island's committed break landscapes: $file" >&2; FAIL=1
      fi ;;
```

Update the script's header comment to say images are checked the same way.

- [ ] **Step 6: Run the checks**

Run: `python3 scripts/break-art/art.py selftest && swift scripts/break-art/contrast.swift --self-test && python3 scripts/break-art/art.py log && ./scripts/install.sh >/dev/null && ./scripts/check-shared-assets.sh build/Island.app; echo "exit $?"`
Expected: `selftest passed`, `self-test passed`, `exit 0`, and `Resources/BreakArt/GENERATION.md` written with the
style and the twelve subjects and no calls.

Then prove the image rule bites: `sips -s format heic Resources/Island.icns --out build/Island.app/Contents/Resources/BreakArt/probe.heic >/dev/null; ./scripts/check-shared-assets.sh build/Island.app; echo "exit $?"; rm build/Island.app/Contents/Resources/BreakArt/probe.heic`
Expected: `error: image that is not one of Island's committed break landscapes: .../probe.heic` and `exit 1`.

- [ ] **Step 7: Commit**

```bash
git add .gitignore scripts/break-art scripts/build-app.sh scripts/check-shared-assets.sh Resources/BreakArt/GENERATION.md
git commit -m "feat(break-art): prompts, capped generation, the contrast measure and bundling"
```

---

### Task 3: Three drafts, then Isaac picks (CHECKPOINT)

**Files:**
- Create (git-ignored): `art-originals/draft/kotor-harbour.*`, `fuji-pagoda.*`, `desert-rider.*`
- Modify: `Resources/BreakArt/spend.tsv`, `Resources/BreakArt/GENERATION.md`

- [ ] **Step 1: Generate the drafts**

Run, one at a time:
`python3 scripts/break-art/art.py generate kotor-harbour --draft`
`python3 scripts/break-art/art.py generate fuji-pagoda --draft`
`python3 scripts/break-art/art.py generate desert-rider --draft`
Expected: a path each, and `spent $0.12 of $5.00` (with the Step 1 draft price) after the third.

- [ ] **Step 2: Measure them**

Run: `swift scripts/break-art/contrast.swift art-originals/draft/*`
Record each image's needed centre scrim.

- [ ] **Step 3: Show Isaac**

Send the three drafts with `SendUserFile` (display render), with each one's needed scrim. Ask:
1. Is the direction right, or what to change (ink, accent, density, mood)? A change edits `art.json`'s style and
   costs about $0.04 per redraft.
2. The scrim numbers: images over 0.6 will look noticeably darker in the middle. Keep the measured scrims, or ask for
   darker centre bands in the finals (`--darker`)?

STOP. Do not generate finals until Isaac answers. Record his answer in the ledger.

- [ ] **Step 4: Commit the log**

```bash
python3 scripts/break-art/art.py log
git add Resources/BreakArt/spend.tsv Resources/BreakArt/GENERATION.md scripts/break-art/art.json
git commit -m "chore(break-art): three drafts for the direction"
```

---

### Task 4: Twelve finals, Isaac approves, then HEIC (CHECKPOINT)

**Files:**
- Create: `Resources/BreakArt/<slug>.heic` (12)
- Modify: `Sources/IslandCore/Breaks/BreakArt.swift` (measured scrims), `Resources/BreakArt/spend.tsv`,
  `Resources/BreakArt/GENERATION.md`
- Test: `Tests/IslandCoreTests/BreakArtTests.swift`

**Interfaces:**
- Consumes: `art.py generate --final [--darker]`, `art.py convert`, `contrast.swift` from Task 2; Isaac's Task 3
  answer.
- Produces: twelve committed HEIC files named by slug, and `BreakArt.catalog` with measured `centreScrim` values.

- [ ] **Step 1: Generate the finals**

For each slug in catalog order, run `python3 scripts/break-art/art.py generate <slug> --final` (with `--darker` if
Isaac asked). If the script refuses on the cap, stop and tell Isaac which slugs are missing and what was spent.

- [ ] **Step 2: Contact sheet**

Run `swift scripts/break-art/contrast.swift art-originals/final/*` for each image's needed scrim. Send the twelve
originals to Isaac with `SendUserFile` (display render) in catalog order, with each slug and its needed scrim in the
caption.

STOP. Ask Isaac to approve or name the subjects to redo. Each named subject is regenerated once with
`art.py generate <slug> --final` (adding `--darker` if its scrim was over 0.75), within the cap. Show the redone ones
and wait for approval.

- [ ] **Step 3: Convert**

For each slug: `python3 scripts/break-art/art.py convert <slug> art-originals/final/<slug>.<ext>` (the file the last
generate printed). Then `swift scripts/break-art/contrast.swift Resources/BreakArt/*.heic`.
Expected: twelve lines, all `OK`, and each file about 1 MB (`ls -lh Resources/BreakArt/*.heic`).

- [ ] **Step 4: Write the failing test**

Add to `BreakArtTests`:

```swift
    @Test func everyImageIsCommittedAndMeasured() {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/BreakArt")
        for slug in BreakArt.slugs {
            let file = folder.appendingPathComponent("\(slug).\(BreakArt.fileExtension)").standardized
            #expect(FileManager.default.fileExists(atPath: file.path), "\(slug) has no image")
        }
        // Measured, not the placeholders: at least one image needs more than the floor.
        #expect(BreakArt.catalog.contains { $0.centreScrim > BreakArt.minimumCentreScrim })
    }
```

Run: `swift test --filter BreakArtTests 2>&1 | grep -E "✘|passed" | tail -3`
Expected: FAIL on the second expectation (the placeholders are all 0.45). If every measured scrim is exactly 0.45,
delete the second expectation instead and note it in the ledger.

- [ ] **Step 5: Write the measured scrims**

Replace the catalog in `BreakArt.swift` with explicit entries, one per slug, using the `contrast.swift` numbers from
Step 3 rounded up to two decimals, for example:

```swift
    public static let catalog: [BreakArtEntry] = [
        BreakArtEntry(slug: "alps-lake", centreScrim: 0.62),
        // one line per slug, in catalog order, with its measured value
    ]
```

and change the doc comment above it to "Centre scrims measured by `scripts/break-art/contrast.swift` on <date>."

- [ ] **Step 6: Run all tests**

Run: `swift test 2>&1 | grep -E "error:|✘|Test run with" | tail -3`
Expected: all pass.

- [ ] **Step 7: Commit**

```bash
python3 scripts/break-art/art.py log
git add Resources/BreakArt Sources/IslandCore/Breaks/BreakArt.swift Tests/IslandCoreTests/BreakArtTests.swift
git commit -m "feat(break-art): the twelve engraved landscapes and their measured scrims"
```

---

### Task 5: The break screen draws the art

**Files:**
- Create: `Sources/Island/Features/Breaks/BreakArtView.swift`
- Modify: `Sources/Island/Features/Breaks/BreakScreen.swift` (model, show, view), `Sources/Island/App/Prefs.swift`
  (defaults), `Sources/Island/App/DebugRouter.swift` (`art=`)

**Interfaces:**
- Consumes: `BreakArt`, `BreakBackground`, `BreakArtRotation`, the two pref keys (Task 1); the HEIC files (Task 4).
- Produces: `BreakArtLibrary.image(_ slug: String) -> NSImage?`; `BreakArtPicker.shared` with `next() -> String?`,
  `peek() -> String?`, `var forced: String?`; `BreakScreenModel.art: String?`;
  `BreakArtView(image: NSImage, slug: String, duration: TimeInterval)`.

- [ ] **Step 1: Defaults**

In `Prefs.registerDefaults()`, add to the dictionary: `.breaksBackground: BreakBackground.prefDefault.rawValue,
.breaksArtQueue: "",`.

- [ ] **Step 2: `BreakArtView.swift`**

```swift
import AppKit
import SwiftUI
import IslandCore

/// Loads the bundled landscapes, keeping only the one in use.
@MainActor
enum BreakArtLibrary {
    private static var cached: (slug: String, image: NSImage)?

    static func image(_ slug: String) -> NSImage? {
        if let cached, cached.slug == slug { return cached.image }
        guard let url = Bundle.main.url(forResource: slug, withExtension: BreakArt.fileExtension,
                                        subdirectory: BreakArt.folder),
              let image = NSImage(contentsOf: url), image.isValid else { return nil }
        cached = (slug, image)
        return image
    }
}

/// Which landscape the next break shows, from the saved rotation (`breaks.art.queue`).
@MainActor
final class BreakArtPicker {
    static let shared = BreakArtPicker()

    /// Set by the debug route: the next break shows this one, once.
    var forced: String?
    private var rotation = BreakArtRotation(stored: Prefs.string(.breaksArtQueue))

    func next() -> String? {
        if let forced {
            self.forced = nil
            return forced
        }
        var generator = SystemRandomNumberGenerator()
        let slug = rotation.next(using: &generator)
        Prefs.set(rotation.stored, .breaksArtQueue)
        return slug
    }

    /// For the Settings preview: the next break's image, not taken.
    func peek() -> String? {
        var generator = SystemRandomNumberGenerator()
        let slug = rotation.peek(using: &generator)
        Prefs.set(rotation.stored, .breaksArtQueue)
        return slug
    }
}

/// A landscape filling the screen, drifting slowly larger over the break, under a scrim that keeps the white text
/// readable: 25% black at the edges, the image's measured value behind the centre, and a band behind the clock.
struct BreakArtView: View {
    let image: NSImage
    let slug: String
    /// The break's length: the drift runs over all of it.
    let duration: TimeInterval
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drifted = false

    var body: some View {
        GeometryReader { proxy in
            let centre = BreakArt.entry(slug)?.centreScrim ?? BreakArt.maximumCentreScrim
            ZStack {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .scaleEffect(BreakArt.driftScale(progress: drifted ? 1 : 0, reduceMotion: reduceMotion))
                    .clipped()
                Color.black.opacity(BreakArt.edgeScrim)
                RadialGradient(colors: [.black.opacity(BreakArt.radialScrim(centre: centre)), .clear], center: .center,
                               startRadius: 0, endRadius: max(proxy.size.width, proxy.size.height) * 0.45)
                LinearGradient(colors: [.black.opacity(0.35), .clear], startPoint: .top,
                               endPoint: UnitPoint(x: 0.5, y: 160 / max(proxy.size.height, 1)))
            }
        }
        .ignoresSafeArea()
        .onAppear {
            withAnimation(.linear(duration: max(1, duration))) { drifted = true }
        }
    }
}
```

- [ ] **Step 3: Wire it into the break screen**

In `BreakScreenModel`, add after `@Published var controlsScreen = 0`:

```swift
    /// The landscape this break shows, or nil for the dimmed desktop. Chosen once per break, shared by every display.
    @Published var art: String?
```

In `BreakWindowController.show()`, as the first line after `isFadingOut = false`:

```swift
        // Each showing is a new break (a break that interrupts a fade out included), so it takes the next image.
        let background = BreakBackground(rawValue: Prefs.string(.breaksBackground)) ?? .prefDefault
        let slug = background == .landscapes ? BreakArtPicker.shared.next() : nil
        model.art = slug.flatMap { BreakArtLibrary.image($0) != nil ? $0 : nil }
```

In `BreakScreenView.body`, add to the outer `.frame(maxWidth: .infinity, maxHeight: .infinity)` chain, before the
existing `.overlay(alignment: .top)`:

```swift
        // Over the blur and the wash (it is opaque), under everything else; an image that fails leaves the desktop.
        .background {
            if let slug = model.art, let image = BreakArtLibrary.image(slug), let session = model.session {
                BreakArtView(image: image, slug: slug, duration: session.endsAt.timeIntervalSince(session.startedAt))
                    .id(session.startedAt)
            }
        }
```

- [ ] **Step 4: The debug route**

In `DebugRouter`, at the start of `runBreaksDebug`, before the `switch`:

```swift
        // `art=<slug>` shows that landscape on the next break; `art=next` leaves the rotation to choose.
        if let art = query["art"], art != "next", BreakArt.entry(art) != nil { BreakArtPicker.shared.forced = art }
```

- [ ] **Step 5: Build, test, install**

Run: `swift build 2>&1 | grep -E "error|Build complete" && swift test 2>&1 | grep -E "✘|Test run with" | tail -1 && ./scripts/install.sh >/dev/null && ./scripts/check-shared-assets.sh build/Island.app; echo "exit $?"`
Expected: `Build complete!`, all tests pass, `exit 0`; `ls build/Island.app/Contents/Resources/BreakArt | wc -l`
prints 12.

- [ ] **Step 6: Verify on screen**

Find the island's display and crop region the way earlier tasks did (the MacBook built-in: `-R495,0,720,250` is the
island; the whole display for a break is `screencapture -x -D1`, which captures only Island's break screen over the
desktop; crop it to the display, never other windows).

1. `open -g "island://debug?breaks=now&seconds=8&art=lofoten"`, wait 2 s, capture the display, view it: Lofoten
   fills the screen, the countdown and message read clearly, the clock reads at the top.
2. Within 2 s of that break ending: `open -g "island://debug?breaks=now&seconds=6&art=next"`, capture: a different
   image (Review Focus 2).
3. `defaults write com.4thstreet.island breaks.background -string dimmedDesktop` then a debug break: the old blurred
   wash, no image. Then `defaults delete com.4thstreet.island breaks.background`.
4. Memory (Review Focus 5): `footprint Island | grep -i "phys_footprint:"` after one debug break and again after three
   more; the second is within 40 MB of the first.

- [ ] **Step 7: Commit**

```bash
git add Sources/Island
git commit -m "feat(breaks): engraved landscapes behind the break screen, rotating per break"
```

---

### Task 6: Settings

**Files:**
- Modify: `Sources/Island/Settings/BreaksSettings.swift`, `Sources/Island/Settings/SettingsPreviews.swift`

**Interfaces:**
- Consumes: `BreakBackground`, `BreakArtPicker.shared.peek()`, `BreakArtLibrary.image(_:)`, `BreakArtView` (Task 5).

- [ ] **Step 1: The picker**

In `BreaksSettings`, add the property after `@AppStorage(PrefKey.breaksMessage.rawValue) ...`:

```swift
    @AppStorage(PrefKey.breaksBackground.rawValue) private var background = BreakBackground.prefDefault.rawValue
```

and, before `SettingsGroup(title: "Sounds")`, a new group:

```swift
                SettingsGroup(title: "Break screen") {
                    PickerRow(title: "Break background", selection: $background) {
                        ForEach(BreakBackground.allCases, id: \.self) { Text($0.title).tag($0.rawValue) }
                    }
                }
```

Pass `background: background` to `BreaksSettingsPreview(...)` in `body`.

- [ ] **Step 2: The preview**

In `BreaksSettingsPreview`, add `let background: String` after `let message: String`, and in `screen` replace the
`LinearGradient(...)` line with:

```swift
            if background == BreakBackground.landscapes.rawValue, let slug = BreakArtPicker.shared.peek(),
               let image = BreakArtLibrary.image(slug) {
                BreakArtView(image: image, slug: slug, duration: 3600)
            } else {
                LinearGradient(colors: [Color(hex: "#20252F") ?? .black, Color(hex: "#0D0F13") ?? .black],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
```

- [ ] **Step 3: Build, install, verify**

Run: `swift build 2>&1 | grep -E "error|Build complete" && ./scripts/install.sh >/dev/null`
Then `open -g "island://debug?settings=show&page=breaks"`, find the Settings window with the window-bounds script used
in earlier tasks, crop it: the preview shows a landscape and the "Break screen" group shows "Break background:
Landscapes". Then a debug break with `art=next` and confirm it shows the image the preview showed.
`open -g "island://debug?settings=close"`.

- [ ] **Step 4: Commit**

```bash
git add Sources/Island/Settings
git commit -m "feat(settings): choose the break background, with the next landscape in the preview"
```

---

### Task 7: Final check

- [ ] **Step 1:** `swift test` (all pass), `./scripts/install.sh`, `./scripts/check-shared-assets.sh build/Island.app`
  (exit 0), `du -sh build/Island.app` (record it; it was 9.8 MB), `python3 scripts/break-art/art.py spent` (at or
  under $5.00).
- [ ] **Step 2:** On the MacBook display (1.54:1), a debug break on each of three images with strong side accents
  (kotor-harbour, big-sur, desert-rider): the accent is in frame (Review Focus 1). On the Studio Display too, if it is
  connected.
- [ ] **Step 3:** Report in Isaac's format with the measured app size, the spend, the crops, and ask whether to merge
  `feat/break-ambience` (it also carries both specs; the muffle is planned separately).
