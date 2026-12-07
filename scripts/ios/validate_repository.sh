#!/usr/bin/env bash
# Static repository checks (no macOS, no network needed).
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
cd "$REPO_ROOT"
problems=0
bad() { echo "  - $*"; problems=$((problems + 1)); }

echo "[validate_repository] shell syntax"
for f in scripts/ios/*.sh; do bash -n "$f" 2>/dev/null || bad "syntax error in $f"; done
echo "[validate_repository] scripts use the shared environment"
for f in scripts/ios/*.sh; do
  [[ "$(basename "$f")" == env.sh ]] && continue
  grep -q 'source .*env.sh' "$f" || bad "$f does not source env.sh (undefined BVN_DIR/STAGE_DIR/... again)"
done
echo "[validate_repository] signing/validation must not swallow errors"
for f in scripts/ios/package_ipa.sh scripts/ios/build_app.sh scripts/ios/validate_ipa.sh scripts/ios/build_pocket2d_ios.sh; do
  grep -nE 'codesign[^#]*\|\| *true|xcodebuild[^#]*\|\| *true' "$f" >/dev/null && bad "$f ignores a signing/build error with '|| true'"
done
echo "[validate_repository] python, JSON, plist, YAML"
python3 - <<'PY' || problems=$((problems + 1))
import json, plistlib, py_compile, glob, sys, re
ok = True
def bad(m):
    global ok; ok = False; print("  - " + m)
for f in glob.glob("tools/*.py") + glob.glob("scripts/ios/*.py"):
    try: compile(open(f, encoding="utf-8").read(), f, "exec")
    except Exception as e: bad("%s: %s" % (f, e))
for f in ("actions.json", "game.config", "rendering.config", "scenes/main.scene"):
    try: json.load(open(f, encoding="utf-8"))
    except Exception as e: bad("%s: %s" % (f, e))
pl = plistlib.load(open("ios/Resources/Info.plist", "rb"))
o = pl.get("UISupportedInterfaceOrientations", [])
if not o or any("Portrait" in x for x in o): bad("Info.plist orientations must be landscape-only")
for k in ("UIRequiresFullScreen", "UIStatusBarHidden"):
    if pl.get(k) is not True: bad("Info.plist %s must be true" % k)
if re.fullmatch(r"[0-9a-f]{40}", open("ios-port/pocket2d/BASE_COMMIT").read().strip()) is None: bad("BASE_COMMIT is not a 40-hex SHA")
try:
    import yaml
    wf = yaml.safe_load(open(".github/workflows/build-ios.yml"))
    runs = [j.get("runs-on") for j in wf["jobs"].values()]
    if any("macos-14" in str(r) for r in runs): bad("workflow uses macos-14, retired by GitHub on 2026-11-02")
    for d in yaml.safe_load(open("ios/project.yml"))["targets"]["BleachVsNarutoPocket"]["dependencies"]:
        if not isinstance(d.get("sdk"), str): bad("project.yml: each sdk dependency must be a single string")
except ImportError:
    print("  (PyYAML not installed: YAML checks skipped)")
sys.exit(0 if ok else 1)
PY
echo "[validate_repository] converters agree with validate_assets.py about input paths"
for s in '"TagAssets" / "shared" / "assets" / "assets"' '"FlashSrc" / "SRC_XFL"' '"BleachVsNaruto" / "shared" / "assets" / "assets" / "config"'; do
  grep -q "$s" tools/convert_bvn.py tools/convert_maps.py tools/convert_effects.py tools/convert_ui.py tools/convert_musou_ui.py || bad "converter path constant changed: $s (update scripts/ios/validate_assets.py)"
done
echo "[validate_repository] patch + engine pin"
[[ -s ios-port/pocket2d/patches/0001-ios-arm64-runtime.patch ]] || bad "engine patch missing"
if [[ "$problems" -gt 0 ]]; then echo "[validate_repository] FAILED ($problems problem group(s))"; exit 1; fi
echo "[validate_repository] OK"
