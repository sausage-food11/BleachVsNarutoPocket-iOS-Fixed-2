#!/usr/bin/env python3
"""Validate source assets and converted output without arbitrary thresholds.

Every expectation is derived from the real source data:
  * the roster comes from tools/convert_bvn.roster() (the converter's own glob of
    the TagAssets SWFs), so "expected fighters" == number of source SWFs;
  * copied directories (faces, bgm, sounds) must match the source file counts;
  * every map SWF must have an output directory and a BVNMaps entry.

  --sources-only   check only the external/ inputs (run BEFORE converting)
  --report FILE    write a JSON report of the derived counts; skipped fighters
                   are reported separately and are not required in outputs.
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
    import convert_bvn as cb
except Exception as exc:
    print("FATAL: cannot import tools/convert_bvn.py (%s: %s). Run scripts/ios/setup_tools.sh first." % (type(exc).__name__, exc))
    sys.exit(2)

EXT = ROOT / "external"
ASSETS = cb.ASSETS
CONFIG = EXT / "BleachVsNaruto" / "shared" / "assets" / "assets" / "config"
TITLE = EXT / "BleachVsNaruto" / "title.png"
CORE_ASSETS = EXT / "BleachVsNaruto" / "CORE_KernelLogic" / "assets"
XFL = EXT / "FlashSrc" / "SRC_XFL"
SWF_MAGIC = (b"FWS", b"CWS", b"ZWS")

SKIP_CHARACTERS = set(getattr(cb, "SKIP_CHARACTERS", {
    "minato", "fz_harribel", "fz_obito", "fz_soifong", "fz_stake", "fz_yin"
}))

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

    # Source validation still checks the complete source roster, including skipped SWFs.
    all_items = cb.roster()
    if not all_items:
        bad("no fighter SWFs found under %s/fighter (converter roster is empty)" % ASSETS.relative_to(ROOT))

    for fid, path, _ in all_items:
        try:
            with path.open("rb") as stream:
                head = stream.read(3)
        except OSError as exc:
            bad("%s unreadable: %s" % (path.relative_to(ROOT), exc))
            continue
        if head not in SWF_MAGIC or path.stat().st_size < 64:
            bad("%s is not a valid SWF (size %d, magic %r; Git LFS pointer or truncated checkout?)" %
                (path.relative_to(ROOT), path.stat().st_size, head))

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

