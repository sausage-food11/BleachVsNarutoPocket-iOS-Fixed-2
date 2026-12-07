#!/usr/bin/env python3
"""Convert 5DPLAY's Bleach vs Naruto character SWFs into Pocket2D assets.

Reads external/TagAssets (git submodule) and writes, all ignored by Git:
  images/bvn/<id>/<sprite>_<n>.png     cropped, de-duplicated frames
  images/bvn/<id>/face_<n>.png         ultimate cut-in faces (bsface*)
  audio/bvn/<id>/<sound>.wav|mp3       timeline and script sounds
  data/bvn/BVNF_<id>.lua   timelines, areas, translated scripts (loaded on demand)

Needs FFDec (JPEXS) and Java: --ffdec defaults to ~/.local/share/ffdec/ffdec-run.
Run with a Python that has Pillow (and NumPy for colour matrix filters), e.g.
  ~/.local/share/bvn-venv/bin/python tools/convert_bvn.py --only ichigo naruto
"""
import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image

sys.path.insert(0, str(Path(__file__).resolve().parent))
import as3lua  # noqa: E402
import swfxml  # noqa: E402

ROOT = Path(__file__).resolve().parent.parent
LUA_ONLY = False
ASSETS = ROOT / "external" / "TagAssets" / "shared" / "assets" / "assets"
CACHE = ROOT / ".cache" / "convert"
DATA = ROOT / "data" / "bvn"
FFDEC = Path(os.environ.get("FFDEC_RUN") or (Path.home() / ".local/share/ffdec/ffdec-run"))
# FighterHitRange.ALL_HIT_RANGES: the CPU's attack ranges, children of AImain frame 2.
HIT_RANGES = ["kanmian", "tkanmian", "kj1mian", "kj2mian", "zh1mian", "zh2mian", "zh3mian", "tzmian", "bsmian", "sbsmian",
              "cbsmian", "kbsmian"]
SPECIAL_NAMES = ("AImain", "bdmn")

# Characters intentionally excluded from this iOS conversion.
# Keep this list synchronized with validate_assets.py.
SKIP_CHARACTERS = {
    "minato",
    "fz_harribel",
    "fz_obito",
    "fz_soifong",
    "fz_stake",
    "fz_yin",
}




def ffdec(*args):
    # stderr is kept so a failing SWF reports WHY (the original discarded it, which
    # made CI failures undiagnosable).
    r = subprocess.run([str(FFDEC), "-config", "autoDeobfuscate=1,simplifyExpressions=1", *args],
                       stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    if r.returncode != 0:
        raise RuntimeError("ffdec %s exited %d: %s" % (" ".join(args[:4]), r.returncode, (r.stderr or "").strip()[-1200:]))


def lua_str(s):
    return json.dumps(s, ensure_ascii=False)


def lua_val(v):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(round(v, 2)) if isinstance(v, float) else str(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, (list, tuple)):
        return "{" + ",".join(lua_val(x) for x in v) + "}"
    if isinstance(v, dict):
        return "{" + ",".join("[%s]=%s" % (lua_val(k), lua_val(x)) for k, x in v.items()) + "}"
    raise TypeError(type(v))


def literal_names(src, fn):
    return set(re.findall(r"\b%s\(\s*\"([^\"]+)\"" % fn, src))


class Converter:
    def __init__(self, swf_path, fid, assist):
        self.swf_path = swf_path
        self.id = fid
        self.assist = assist
        self.work = CACHE / fid
        self.work.mkdir(parents=True, exist_ok=True)

