#!/usr/bin/env bash
# Fetch Pocket2D at the pinned commit (ios-port/pocket2d/BASE_COMMIT), prove the
# iOS patch applies BEFORE applying it, then apply it.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

SHA="$(pocket2d_base_commit)"
[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || die "BASE_COMMIT is not a 40-hex SHA: '$SHA'"
PATCH="$REPO_ROOT/ios-port/pocket2d/patches/0001-ios-arm64-runtime.patch"
[[ -s "$PATCH" ]] || die "patch missing: $PATCH"

rm -rf "$POCKET2D_DIR"; mkdir -p "$POCKET2D_DIR"
git init -q "$POCKET2D_DIR"
cd "$POCKET2D_DIR"
git config user.email "ci@local"; git config user.name "ci"
git remote add origin "$POCKET2D_REPO_URL"
log "fetching $POCKET2D_REPO_URL @ $SHA"
git fetch -q --depth 1 origin "$SHA" 2>"$LOG_DIR/pocket2d-fetch.err" \
  || die "commit $SHA is not available from $POCKET2D_REPO_URL (see $LOG_DIR/pocket2d-fetch.err). Fix ios-port/pocket2d/BASE_COMMIT."
git checkout -q FETCH_HEAD
ACTUAL="$(git rev-parse HEAD)"
[[ "$ACTUAL" == "$SHA" ]] || die "checked out $ACTUAL but BASE_COMMIT is $SHA"

log "checking that the iOS patch applies cleanly"
git apply --check "$PATCH" 2>"$LOG_DIR/pocket2d-patch-check.err" \
  || die "ios patch does not apply to $SHA (see $LOG_DIR/pocket2d-patch-check.err). Regenerate it per ios-port/README.md."
git apply "$PATCH"

# Files the patch's own CMake and the staging step rely on.
for f in cmake/toolchains/ios-arm64.cmake src/app/ios/CMakeLists.txt src/app/ios/PocketIOSRuntime.cpp \
         src/app/ios/PocketVirtualInput.h src/app/runtime/runtime_bootstrap.cpp src/app/runtime/AgentSession.cpp \
         src/app/runtime/AgentSupervisor.cpp src/app/runtime/AgentReplay.cpp src/app/runtime/AgentMcpServer.cpp \
         src/app/runtime/RuntimeApp.h cmake/GameEngineSDL.cmake; do
  [[ -f "$f" ]] || die "expected file missing after patch: $f (engine layout changed?)"
done
[[ -d .engine/system && -n "$(ls -A .engine/system)" ]] || die ".engine/system missing/empty in the engine checkout (needed for offline resources)"
{ echo "pocket2d $ACTUAL"; echo "patch $(shasum -a 256 "$PATCH" | awk '{print $1}')"; } | tee "$LOG_DIR/pocket2d-revision.txt"
[[ -n "${GITHUB_ENV:-}" ]] && echo "POCKET2D_DIR=$POCKET2D_DIR" >> "$GITHUB_ENV"
log "OK: engine at $POCKET2D_DIR"
