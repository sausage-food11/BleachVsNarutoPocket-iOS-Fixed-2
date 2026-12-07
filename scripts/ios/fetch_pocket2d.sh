
#!/usr/bin/env bash
# Fetch pinned Pocket2D, apply the iOS engine patch,
# and apply iOS-specific compatibility fixes.

set -euo pipefail

# --------------------------------------------------
# 0. Load shared environment
# --------------------------------------------------

# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

# --------------------------------------------------
# 1. Validate commit and patch
# --------------------------------------------------

SHA="$(pocket2d_base_commit)"

[[ "$SHA" =~ ^[0-9a-f]{40}$ ]] \
    || die "BASE_COMMIT is not a 40-hex SHA: '$SHA'"

PATCH="$REPO_ROOT/ios-port/pocket2d/patches/0001-ios-arm64-runtime.patch"

[[ -s "$PATCH" ]] || die "patch missing: $PATCH"

# --------------------------------------------------
# 2. Fetch Pocket2D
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
    || die "Pocket2D commit unavailable. See $LOG_DIR/pocket2d-fetch.err"

git checkout -q FETCH_HEAD

ACTUAL="$(git rev-parse HEAD)"

[[ "$ACTUAL" == "$SHA" ]] \
    || die "checked out $ACTUAL but BASE_COMMIT is $SHA"

# --------------------------------------------------
# 3. Apply existing iOS patch
# --------------------------------------------------

log "checking iOS patch"

git apply --check "$PATCH" \
    2>"$LOG_DIR/pocket2d-patch-check.err" \
    || die "iOS patch does not apply. See $LOG_DIR/pocket2d-patch-check.err"

git apply "$PATCH"

log "iOS engine patch applied"

# --------------------------------------------------
# 4. Fix Lua system() unavailable on iOS
# --------------------------------------------------

LUA_LOSLIB="$POCKET2D_DIR/thirdparty/Lua/loslib.c"

[[ -f "$LUA_LOSLIB" ]] \
    || die "Lua loslib.c not found: $LUA_LOSLIB"

log "fixing Lua os.execute() for iOS"

python3 - "$LUA_LOSLIB" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

correct = "#define l_system(cmd) ((cmd) == NULL ? 0 : -1) /* system() unavailable on iOS */"

# Upgrade the previous incorrect fix if it is already present.
if "system() unavailable on iOS" in source:
    if correct in source:
        print("[pocket2d] Lua iOS fix already correct")
        sys.exit(0)

    old_pattern = re.compile(
        r"(?m)^[ \t]*#define[ \t]+l_system\(cmd\)[ \t]+\(-1\)"
        r"[ \t]*/\* system\(\) unavailable on iOS \*/[ \t]*$"
    )

    updated, count = old_pattern.subn(correct, source, count=1)

    if count != 1:
        print("[pocket2d] ERROR: unknown previous Lua iOS fix")
        sys.exit(1)

    path.write_text(updated, encoding="utf-8")
    print("[pocket2d] upgraded Lua iOS fix")
    sys.exit(0)

# Patch the upstream default system() definition.
pattern = re.compile(
    r"(?m)^([ \t]*)#define[ \t]+l_system\(cmd\)[ \t]+"
    r"system\(cmd\)[ \t]*/\* default definition \*/[ \t]*$"
)

replacement = """#if defined(__APPLE__)
#include <TargetConditionals.h>
#endif

#if defined(TARGET_OS_IPHONE) && TARGET_OS_IPHONE
#define l_system(cmd) ((cmd) == NULL ? 0 : -1) /* system() unavailable on iOS */
#else
#define l_system(cmd) system(cmd) /* default definition */
#endif"""

updated, count = pattern.subn(replacement, source, count=1)

if count != 1:
    print("[pocket2d] ERROR: expected Lua l_system definition not found")
    for number, line in enumerate(source.splitlines(), 1):
        if "l_system" in line or "system(cmd)" in line:
            print(f"{number}: {line}")
    sys.exit(1)

path.write_text(updated, encoding="utf-8")
print("[pocket2d] Lua iOS fix applied")
PY

# --------------------------------------------------
# 5. Fix ApplicationAPI.cpp std::system()
# --------------------------------------------------

APPLICATION_API="$POCKET2D_DIR/src/engine/scripting/luaapi/ApplicationAPI.cpp"

[[ -f "$APPLICATION_API" ]] \
    || die "ApplicationAPI.cpp not found: $APPLICATION_API"

log "fixing ApplicationAPI.cpp"

python3 - "$APPLICATION_API" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

# SDL_OpenURL is declared in SDL_misc.h.
if '#include "SDL3/SDL_misc.h"' not in source:
    if '#include "SDL3/SDL.h"' not in source:
        print("[pocket2d] ERROR: SDL3/SDL.h include not found")
        sys.exit(1)

    source = source.replace(
        '#include "SDL3/SDL.h"',
        '#include "SDL3/SDL.h"\n#include "SDL3/SDL_misc.h"',
        1
    )

new_function = """void CppApplicationOpenURL(const std::string &url) {
    [[maybe_unused]] const bool result = SDL_OpenURL(url.c_str());
}"""

if "SDL_OpenURL(url.c_str())" not in source:
    pattern = re.compile(
        r"void\s+CppApplicationOpenURL\s*"
        r"\(\s*const\s+std::string\s*&\s*url\s*\)\s*"
        r"\{.*?\n\}",
        re.DOTALL,
    )

    updated, count = pattern.subn(new_function, source, count=1)

    if count != 1:
        print("[pocket2d] ERROR: CppApplicationOpenURL implementation not found")
        for number, line in enumerate(source.splitlines(), 1):
            if "CppApplicationOpenURL" in line or "std::system" in line:
                print(f"{number}: {line}")
        sys.exit(1)

    source = updated

if "SDL_OpenURL(url.c_str())" not in source:
    print("[pocket2d] ERROR: SDL_OpenURL replacement failed")
    sys.exit(1)

path.write_text(source, encoding="utf-8")
print("[pocket2d] ApplicationAPI now uses SDL_OpenURL")
PY

# --------------------------------------------------
# 6. Verify required engine files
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
        || die "required engine file missing: $f"
done

# --------------------------------------------------
# 7. Verify iOS compatibility fixes
# --------------------------------------------------

grep -Fq \
    '((cmd) == NULL ? 0 : -1)' \
    "$LUA_LOSLIB" \
    || die "Lua os.execute() fix verification failed"

grep -Fq \
    'SDL_OpenURL(url.c_str())' \
    "$APPLICATION_API" \
    || die "ApplicationAPI SDL_OpenURL verification failed"

if grep -Fq 'std::system' "$APPLICATION_API"; then
    die "ApplicationAPI still contains std::system()"
fi

log "Lua iOS compatibility verified"
log "ApplicationAPI iOS compatibility verified"

# --------------------------------------------------
# 8. Verify offline engine resources
# --------------------------------------------------

[[ -d .engine/system && -n "$(ls -A .engine/system)" ]] \
    || die ".engine/system missing or empty"

# --------------------------------------------------
# 9. Record revision
# --------------------------------------------------

{
    echo "pocket2d $ACTUAL"
    echo "patch $(shasum -a 256 "$PATCH" | awk '{print $1}')"
    echo "lua_fix system_disabled_on_ios"
    echo "lua_execute_nil_returns_false"
    echo "application_api_fix SDL_OpenURL"
} | tee "$LOG_DIR/pocket2d-revision.txt"

[[ -n "${GITHUB_ENV:-}" ]] \
    && echo "POCKET2D_DIR=$POCKET2D_DIR" >> "$GITHUB_ENV"

log "OK: engine at $POCKET2D_DIR"
