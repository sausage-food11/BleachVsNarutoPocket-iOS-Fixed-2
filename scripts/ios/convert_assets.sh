#!/usr/bin/env bash
# Run the game's own converters in the README order:
#   convert_bvn -> convert_maps -> convert_effects -> convert_ui -> convert_musou_ui
# (musou_ui last: it cuts the faces convert_maps produced.) Deterministic order,
# one log per converter, any converter failure fails the build.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
cd "$REPO_ROOT"

PY="$BVN_VENV/bin/python"
[[ -x "$PY" ]] || die "Python venv missing at $BVN_VENV (run scripts/ios/setup_tools.sh)"
[[ -x "$FFDEC_RUN" ]] || die "FFDec missing at $FFDEC_RUN (run scripts/ios/setup_tools.sh)"
JOBS="${CONVERT_JOBS:-$(sysctl -n hw.ncpu 2>/dev/null || nproc 2>/dev/null || echo 2)}"

# Source layout is checked by the Python validator (derives paths from the
# converters' own constants instead of guessing them).
"$PY" "$REPO_ROOT/scripts/ios/validate_assets.py" --sources-only 2>&1 | tee "$LOG_DIR/validate_sources.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "source assets missing/corrupt, see $LOG_DIR/validate_sources.log"

run() {
  local name="$1"; shift
  log "running $* (log: $LOG_DIR/${name}.log)"
  local t0=$SECONDS
  "$PY" "$@" 2>&1 | tee "$LOG_DIR/${name}.log"
  local status="${PIPESTATUS[0]}"
  if [[ "$status" -ne 0 ]]; then
    die "$name FAILED (exit $status); see $LOG_DIR/${name}.log"
  fi
  log "$name finished in $((SECONDS - t0))s"
}

# --missing: resume; characters whose generated Lua already exists (restored
# cache or an earlier interrupted run) are skipped. The Lua file is written last,
# so a half-converted character is always redone.
run convert_bvn      tools/convert_bvn.py --missing --jobs "$JOBS"
run convert_maps     tools/convert_maps.py
run convert_effects  tools/convert_effects.py
run convert_ui       tools/convert_ui.py
run convert_musou_ui tools/convert_musou_ui.py
log "all converters finished"
