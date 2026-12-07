#!/usr/bin/env bash
# Validate converted assets against the SOURCE data (no arbitrary thresholds).
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
cd "$REPO_ROOT"
"$BVN_VENV/bin/python" "$REPO_ROOT/scripts/ios/validate_assets.py" --report "$REPORT_DIR/asset_conversion_report.json" \
  2>&1 | tee "$LOG_DIR/validate_assets.log"
exit "${PIPESTATUS[0]}"
