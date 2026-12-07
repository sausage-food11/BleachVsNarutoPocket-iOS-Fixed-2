#!/usr/bin/env python3
"""Validate source assets and converted output without arbitrary thresholds.

Every expectation is derived from the real source data:
  * the roster comes from tools/convert_bvn.roster() (the converter's own glob of
    the TagAssets SWFs), so "expected fighters" == number of source SWFs;
  * copied directories (faces, bgm, sounds) must match the source file counts;
  * every map SWF must have an output directory and a BVNMaps entry.

  --sources-only   check only the external/ inputs (run BEFORE converting)
  --report FILE    write a JSON report of the derived counts
Exit status is non-zero on any problem; each problem is printed.
"""
import argparse
import json
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
try:
    import convert_bvn as cb  # roster(), ASSETS: the converter's own view of the inputs
except Exception as exc:  # missing Pillow etc.
    print("FATAL: cannot import tools/convert_bvn.py (%s: %s). Run scripts/ios/setup_tools.sh first." % (type(exc).__name__, exc))
    sys.exit(2)

EXT = ROOT / "external"
ASSETS = cb.ASSETS
CONFIG = EXT / "BleachVsNaruto" / "shared" / "assets" / "assets" / "config"      # convert_maps/convert_musou_ui
TITLE = EXT / "BleachVsNaruto" / "title.png"                                      # convert_maps: config.parents[3]/title.png
CORE_ASSETS = EXT / "BleachVsNaruto" / "CORE_KernelLogic" / "assets"             # convert_ui.CORE_ASSETS
XFL = EXT / "FlashSrc" / "SRC_XFL"                                                # convert_effects / convert_ui / convert_musou_ui
SWF_MAGIC = (b"FWS", b"CWS", b"ZWS")

problems, warnings = [], []


def bad(msg):
    problems.append(msg)
    print("  MISSING/INVALID: " + msg)


def count_files(d, pattern="*"):
    return sum(1 for f in d.rglob(pattern) if f.is_file()) if d.is_dir() else 0


def check_sources():
    print("[validate_assets] checking SOURCE inputs under external/")
    for sub in ("TagAssets", "BleachVsNaruto", "FlashSrc"):
        if not (EXT / sub).is_dir() or not any((EXT / sub).iterdir()):
            bad("external/%s is empty or missing (run scripts/ios/fetch_dependencies.sh)" % sub)
    if problems:
        return
    if not ASSETS.is_dir():
        bad("%s (TagAssets layout changed? converter expects shared/assets/assets)" % ASSETS.relative_to(ROOT))
        return
    items = cb.roster()
    if not items:
        bad("no fighter SWFs found under %s/fighter (converter roster is empty)" % ASSETS.relative_to(ROOT))
    for fid, path, _ in items:
        try:
            head = path.open("rb").read(3)
        except OSError as exc:
            bad("%s unreadable: %s" % (path.relative_to(ROOT), exc))
            continue
        if head not in SWF_MAGIC or path.stat().st_size < 64:
            bad("%s is not a valid SWF (size %d, magic %r; Git LFS pointer or truncated checkout?)" % (path.relative_to(ROOT), path.stat().st_size, head))
    for sub in ("map", "face", "bgm", "sounds"):
        if not (ASSETS / sub).is_dir():
            bad("%s missing" % (ASSETS / sub).relative_to(ROOT))
    if not list((ASSETS / "map").glob("*.swf")):
        bad("no map SWFs under %s" % (ASSETS / "map").relative_to(ROOT))
    for name in ("fighter.json", "assist.json", "map.json", "mission.json"):
        f = CONFIG / name
        try:
            json.loads(f.read_text(encoding="utf-8"))
        except Exception as exc:
            bad("%s: %s" % (f.relative_to(ROOT), exc))
    try:
        ET.parse(CONFIG / "select.xml")
    except Exception as exc:
        bad("%s: %s" % ((CONFIG / "select.xml").relative_to(ROOT), exc))
    for f in (TITLE,):
        if not f.is_file() or f.stat().st_size == 0:
            bad(str(f.relative_to(ROOT)))
    for d in (XFL / "effect", XFL / "ui", XFL / "#swc" / "sound", CORE_ASSETS):
        if not d.is_dir():
            bad(str(d.relative_to(ROOT)))
    icon = EXT / "BleachVsNaruto" / "SHELL_Pc" / "lib" / "icon" / "512x512.png"
    if not icon.is_file():
        warnings.append("original app icon missing: %s (the app will have an empty icon set)" % icon.relative_to(ROOT))
    print("[validate_assets] source roster: %d SWFs (%d fighters, %d assists, %d mooks), %d maps" % (
        len(items), sum(1 for i in items if not i[2] and not i[0].startswith("xb/")),
        sum(1 for i in items if i[2]), sum(1 for i in items if i[0].startswith("xb/")),
        len(list((ASSETS / "map").glob("*.swf")))))


def check_outputs():
    from PIL import Image
    print("[validate_assets] checking CONVERTED output against the source roster")
    report = {"status": "ok"}
    gen = ROOT / "component_types" / "generated"
    for mod in ("BVNMaps", "BVNConfig", "BVNFxData", "BVNMusouConfig", "BVNUIData"):
        f = gen / (mod + ".lua")
        if not f.is_file() or f.stat().st_size == 0:
            bad("component_types/generated/%s.lua" % mod)
    items = cb.roster()
    used = cb.referenced_ids()
    if used is not None:
        skipped = sorted(i[0] for i in items if i[0] not in used)
        print("[validate_assets] %d roster SWF(s) are not referenced by the game config and are not required: %s" % (len(skipped), ", ".join(skipped) or "-"))
        items = [i for i in items if i[0] in used]
    else:
        print("[validate_assets] game config could not be mapped to the roster: every SWF is required")
    missing_lua, missing_img = [], []
    frames = 0
    for fid, _, _ in items:
        lua = ROOT / "data" / "bvn" / ("BVNF_" + re.sub(r"\W", "_", fid) + ".lua")
        if not lua.is_file() or lua.stat().st_size == 0:
            missing_lua.append(fid)
        d = ROOT / "images" / "bvn" / fid
        n = count_files(d, "*.png")
        frames += n
        if n == 0:
            missing_img.append(fid)
    if missing_lua:
        bad("no generated fight script for: " + ", ".join(missing_lua))
    if missing_img:
        bad("no converted frames for: " + ", ".join(missing_img))
    report["required_roster"] = len(items)
    report["fight_scripts"] = len(items) - len(missing_lua)
    report["fighter_frames"] = frames

    # Directories copied verbatim by convert_maps must match the source exactly.
    for sub, dst in (("face", ROOT / "images" / "bvn" / "face"), ("bgm", ROOT / "audio" / "bvn" / "bgm")):
        src_n, dst_n = count_files(ASSETS / sub), count_files(dst)
        report[sub + "_files"] = dst_n
        if dst_n != src_n or src_n == 0:
            bad("%s: %d files converted vs %d in source" % (dst.relative_to(ROOT), dst_n, src_n))
    for f in (ASSETS / "sounds").glob("*.mp3"):
        if not (ROOT / "audio" / "bvn" / f.name).is_file():
            bad("audio/bvn/%s not copied from sounds/" % f.name)
    # Maps: output directory + BVNMaps entry for every source map.
    maps_lua = (gen / "BVNMaps.lua").read_text(encoding="utf-8") if (gen / "BVNMaps.lua").is_file() else ""
    map_swfs = sorted((ASSETS / "map").glob("*.swf"))
    for m in map_swfs:
        if count_files(ROOT / "images" / "bvn" / "map" / m.stem, "*.png") == 0:
            bad("no converted layers for map %s" % m.stem)
        if json.dumps(m.stem) not in maps_lua:
            bad("BVNMaps.lua has no entry for map %s" % m.stem)
    report["maps"] = len(map_swfs)
    # UI / effects / MUSOU
    ui_lua = list((ROOT / "data" / "bvn" / "ui").glob("*.lua"))
    report["ui_screen_movies"] = len(ui_lua)
    if not ui_lua:
        bad("data/bvn/ui/*.lua (convert_ui produced no screens)")
    for d in ("images/bvn/ui", "images/bvn/ui/musou", "images/bvn/fx"):
        if count_files(ROOT / d, "*.png") == 0:
            bad(d + " has no PNG output")
    # Files shipped in the repository itself.
    for f in ("fonts/bvn.ttf", "actions.json", "game.config", "rendering.config", "scenes/main.scene"):
        if not (ROOT / f).is_file() or (ROOT / f).stat().st_size == 0:
            bad(f)
    for f in ("actions.json", "game.config", "rendering.config", "scenes/main.scene"):
        try:
            json.loads((ROOT / f).read_text(encoding="utf-8"))
        except Exception as exc:
            bad("%s is not valid JSON: %s" % (f, exc))
    if not list((ROOT / "component_types").glob("BVN*.lua")):
        bad("component_types/BVN*.lua missing")
    # Every PNG must at least have a decodable header (catches truncated writes).
    corrupt, total = [], 0
    for f in sorted((ROOT / "images").rglob("*.png")):
        total += 1
        try:
            with Image.open(f) as im:
                im.verify()
        except Exception:
            corrupt.append(str(f.relative_to(ROOT)))
    report["png_total"] = total
    report["png_corrupt"] = len(corrupt)
    if corrupt:
        bad("%d corrupt PNG(s), e.g. %s" % (len(corrupt), ", ".join(corrupt[:5])))
    report["audio_files"] = sum(count_files(ROOT / "audio", p) for p in ("*.wav", "*.mp3"))
    if report["audio_files"] == 0:
        bad("no audio files under audio/")
    return report


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sources-only", action="store_true")
    ap.add_argument("--report", type=Path)
    args = ap.parse_args()
    check_sources()
    report = {"status": "ok"}
    if not args.sources_only and not problems:
        report = check_outputs()
    for w in warnings:
        print("  WARNING: " + w)
    if problems:
        report = {"status": "failed", "problems": problems}
    report["warnings"] = warnings
    if args.report:
        args.report.parent.mkdir(parents=True, exist_ok=True)
        args.report.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    if problems:
        print("[validate_assets] FAILED: %d problem(s)" % len(problems))
        sys.exit(1)
    print("[validate_assets] OK " + json.dumps({k: v for k, v in report.items() if k not in ("status", "warnings")}))


if __name__ == "__main__":
    main()
