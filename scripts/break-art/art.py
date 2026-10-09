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
# PRICES: per image, from https://ai.google.dev/gemini-api/docs/pricing on 2026-10-09 (Pro 4K $0.24, standard 1K $0.039).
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
    # Crop away any paper margin or ruled frame (border.swift finds them), then the largest centred 16:9 inside
    # what is left, then scale to 3840 by 2160.
    found = subprocess.run(["swift", os.path.join(ROOT, "scripts/break-art/border.swift"), source],
                           capture_output=True, text=True, check=True).stdout.split()
    left, top, right, bottom = (float(v) for v in found)
    x0, y0 = width * left, height * top
    content_w, content_h = width * (1 - left - right), height * (1 - top - bottom)
    if content_w * 9 > content_h * 16:
        crop_w, crop_h = int(content_h * 16 / 9), int(content_h)
    else:
        crop_w, crop_h = int(content_w), int(content_w * 9 / 16)
    offset_x = int(x0 + (content_w - crop_w) / 2)
    offset_y = int(y0 + (content_h - crop_h) / 2)
    target = os.path.join(ROOT, "Resources/BreakArt", f"{slug}.heic")
    with tempfile.TemporaryDirectory() as tmp:
        cropped = os.path.join(tmp, "cropped.png")
        subprocess.run(["sips", "--cropToHeightWidth", str(crop_h), str(crop_w), "--cropOffset", str(offset_y),
                        str(offset_x), source, "--out", cropped], check=True, capture_output=True)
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
