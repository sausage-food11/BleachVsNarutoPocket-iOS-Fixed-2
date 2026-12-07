#!/usr/bin/env bash
# Quick sanity check you can run on ANY machine (Windows Git Bash, Linux, macOS)
# before pushing, and as the first CI step:
#   bash scripts/ios/preflight.sh          # local: parent repo + static checks
#   bash scripts/ios/preflight.sh --ci     # also requires external/ to be fetched
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
require_cmd git; require_cmd bash; require_cmd python3 "needed by the validators"
cd "$REPO_ROOT"
[[ ! -e .gitmodules ]] || die ".gitmodules still exists: dependencies are fetched by scripts/ios/fetch_dependencies.sh, delete .gitmodules (misleading entries)"
if [[ "${1:-}" == "--ci" ]]; then
  for d in $(lock_entries | cut -d'|' -f1); do [[ -e "$d/.git" ]] || die "$d not fetched (run scripts/ios/fetch_dependencies.sh)"; done
fi
bash scripts/ios/validate_repository.sh
log "preflight OK"
