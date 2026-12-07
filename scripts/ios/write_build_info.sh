#!/usr/bin/env bash
# Record exactly which sources produced this build.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
cd "$REPO_ROOT"
sub() { git -C "$1" rev-parse HEAD 2>/dev/null || echo "not-checked-out"; }
P2D="$(grep -m1 '^pocket2d ' "$LOG_DIR/pocket2d-revision.txt" 2>/dev/null | awk '{print $2}' || true)"
python3 - "$REPORT_DIR/build_info.json" <<PY
import json, sys, subprocess, datetime, os
def sh(c): return subprocess.run(c, shell=True, capture_output=True, text=True).stdout.strip()
json.dump({
  "game_repo_commit": "$(git rev-parse HEAD 2>/dev/null || echo unknown)",
  "pocket2d_commit": "${P2D:-unknown}",
  "submodules": {"external/TagAssets": "$(sub external/TagAssets)", "external/BleachVsNaruto": "$(sub external/BleachVsNaruto)", "external/FlashSrc": "$(sub external/FlashSrc)"},
  "xcode": sh("xcodebuild -version | tr '\n' ' '"), "macos": sh("sw_vers -productVersion"),
  "runner_image": os.environ.get("ImageVersion", ""), "built_at": datetime.datetime.now(datetime.timezone.utc).isoformat()
}, open(sys.argv[1], "w"), indent=2)
PY
cat "$REPORT_DIR/build_info.json"
