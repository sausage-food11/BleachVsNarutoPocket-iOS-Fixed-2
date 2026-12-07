
#!/usr/bin/env bash
# Fetch Pocket2D at the pinned commit, apply the iOS patch,
# then disable Lua system() on iOS.

set -euo pipefail

# Load shared environment.
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

# --------------------------------------------------
# 1. Validate Pocket2D commit and patch
# --------------------------------------------------

SHA="$(pocket2d_base_commit)"

[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] \
  || die "BASE_COMMIT is not a 40-hex SHA: '$SHA'"

PATCH="$REPO_ROOT/ios-port/pocket2d/patches/0001-ios-arm64-runtime.patch"

[[ -s "$PATCH" ]] || die "patch missing: $PATCH"

# --------------------------------------------------
# 2. Fetch Pocket2D source
# --------------------------------------------------

rm -rf "$POCKET2D_DIR"
mkdir -p "$POCKET2D_DIR"

git init -q "$POCKET2D_DIR"

cd "$POCKET2D_DIR"

git config user.email "ci@local"
git config user.name "ci"

git remote add origin "$POCKET2D_REPO_URL"

log "fetching $POCKET2D_REPO_URL @ $SHA"

git fetch -q --depth 1 origin "$SHA" \
  2>"$LOG_DIR/pocket2d-fetch.err" \
  || die "commit $SHA is not available from $POCKET2D_REPO_URL (see $LOG_DIR/pocket2d-fetch.err). Fix ios-port/pocket2d/BASE_COMMIT."

git checkout -q FETCH_HEAD

ACTUAL="$(git rev-parse HEAD)"

[[ "$ACTUAL" == "$SHA" ]] \
  || die "checked out $ACTUAL but BASE_COMMIT is $SHA"

# --------------------------------------------------
# 3. Check and apply existing iOS engine patch
# --------------------------------------------------

log "checking that the iOS patch applies cleanly"

git apply --check "$PATCH" \
  2>"$LOG_DIR/pocket2d-patch-check.err" \
  || die "ios patch does not apply to $SHA (see $LOG_DIR/pocket2d-patch-check.err). Regenerate it per ios-port/README.md."

git apply "$PATCH"

log "iOS engine patch applied"

# --------------------------------------------------
# 4. Fix Lua system() unavailable on iOS
# --------------------------------------------------

LUA_LOSLIB="$POCKET2D_DIR/thirdparty/Lua/loslib.c"

[[ -f "$LUA_LOSLIB" ]] \
  || die "Lua loslib.c not found: $LUA_LOSLIB"

log "patching Lua os.execute() for iOS"

python3 - "$LUA_LOSLIB" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
source = path.read_text()

marker = "system() unavailable on iOS"

# Avoid applying the same modification twice.
if marker in source:
    print("[pocket2d] Lua iOS fix already present")
    sys.exit(0)

pattern = re.compile(
    r"(?m)^([ \t]*)#define[ \t]+l_system\(cmd\)[ \t]+"
    r"system\(cmd\)[ \t]*/\* default definition \*/[ \t]*$"
)

replacement = """#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE
#define l_system(cmd) (-1) /* system() unavailable on iOS */
#else
#define l_system(cmd) system(cmd) /* default definition */
#endif"""

updated, count = pattern.subn(replacement, source, count=1)

if count != 1:
    print("[pocket2d] ERROR: expected l_system definition not found")

    for number, line in enumerate(source.splitlines(), 1):
        if "l_system" in line or "system(cmd)" in line:
            print(f"{number}: {line}")

    sys.exit(1)

path.write_text(updated)

print("[pocket2d] OK: Lua system() disabled on iOS")
PY

# --------------------------------------------------
# 5. Verify required engine files
# --------------------------------------------------

for f in \
  cmake/toolchains/ios-arm64.cmake \
  src/app/ios/CMakeLists.txt \
  src/app/ios/PocketIOSRuntime.cpp \
  src/app/ios/PocketVirtualInput.h \
  src/app/runtime/runtime_bootstrap.cpp \
  src/app/runtime/AgentSession.cpp \
  src/app/runtime/AgentSupervisor.cpp \
  src/app/runtime/AgentReplay.cpp \
  src/app/runtime/AgentMcpServer.cpp \
  src/app/runtime/RuntimeApp.h \
  cmake/GameEngineSDL.cmake
do
  [[ -f "$f" ]] \
    || die "expected file missing after patch: $f (engine layout changed?)"
done

# Verify Lua fix.
grep -q "system() unavailable on iOS" "$LUA_LOSLIB" \
  || die "Lua iOS system() fix verification failed"

# Verify offline engine resources.
[[ -d .engine/system && -n "$(ls -A .engine/system)" ]] \
  || die ".engine/system missing/empty in the engine checkout (needed for offline resources)"

# --------------------------------------------------
# 6. Save revision information
# --------------------------------------------------

{
  echo "pocket2d $ACTUAL"
  echo "patch $(shasum -a 256 "$PATCH" | awk '{print $1}')"
  echo "lua_fix system_disabled_on_ios"
} | tee "$LOG_DIR/pocket2d-revision.txt"

[[ -n "${GITHUB_ENV:-}" ]] \
  && echo "POCKET2D_DIR=$POCKET2D_DIR" >> "$GITHUB_ENV"

log "OK: engine at $POCKET2D_DIR"
