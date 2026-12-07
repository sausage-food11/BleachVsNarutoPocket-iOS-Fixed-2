#!/usr/bin/env bash
# Fetch the three asset repositories into external/ at the SHAs pinned in
# ios-port/dependencies.lock. No Git submodules / gitlinks are needed, so a fresh
# clone (or the CI runner) works with ZERO manual repository repair.
# If a pinned SHA no longer exists upstream, falls back to the remote default
# branch (ALLOW_UNPINNED_FALLBACK=1, default) and records that loudly.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
cd "$REPO_ROOT"
FALLBACK="${ALLOW_UNPINNED_FALLBACK:-1}"
: > "$REPORT_DIR/dependencies.txt"

while IFS='|' read -r path url sha; do
  log "== $path @ $sha"
  # A leftover tracked/plain/gitlink directory from older setups is replaced.
  rm -rf "$path"; mkdir -p "$path"
  git -C "$path" init -q
  git -C "$path" remote add origin "$url"
  if git -C "$path" fetch -q --depth 1 origin "$sha" 2>"$LOG_DIR/fetch-$(basename "$path").err"; then
    git -C "$path" checkout -q FETCH_HEAD
    status="pinned"
  elif [[ "$FALLBACK" == "1" ]]; then
    warn "pinned commit $sha not available from $url; using the remote default branch HEAD instead"
    git -C "$path" fetch -q --depth 1 origin HEAD || die "cannot fetch $url at all (see $LOG_DIR/fetch-$(basename "$path").err)"
    git -C "$path" checkout -q FETCH_HEAD
    status="UNPINNED-FALLBACK"
  else
    die "commit $sha not available from $url"
  fi
  actual="$(git -C "$path" rev-parse HEAD)"
  echo "$path $actual $status (lock: $sha)" | tee -a "$REPORT_DIR/dependencies.txt"
  [[ -n "$(ls -A "$path" | grep -v '^\.git$' || true)" ]] || die "$path is empty after checkout"
done < <(lock_entries)
log "OK: dependencies fetched (see $REPORT_DIR/dependencies.txt)"
