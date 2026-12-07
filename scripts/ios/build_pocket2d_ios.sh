#!/usr/bin/env bash
# Build Pocket2D + SDL3/SDL_image/SDL_ttf/SDL_mixer + Box2D + Lua for iOS arm64
# (static), fuse the archives into ios/Vendor/libpocket2d.a and verify them.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
[[ -d "$POCKET2D_DIR/.git" ]] || die "no engine checkout at $POCKET2D_DIR (run scripts/ios/fetch_pocket2d.sh)"
require_cmd xcrun; require_cmd cmake; require_cmd ninja

BUILD="$POCKET2D_DIR/build-ios"
VENDOR="$REPO_ROOT/ios/Vendor"
LIB="$VENDOR/libpocket2d.a"
SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
log "SDK: $SDK"

cmake -S "$POCKET2D_DIR" -B "$BUILD" -G Ninja \
  --toolchain "$POCKET2D_DIR/cmake/toolchains/ios-arm64.cmake" \
  -DPOCKET_IOS_RUNTIME=ON -DBUILD_TESTING=OFF -DCMAKE_BUILD_TYPE=Release \
  2>&1 | tee "$LOG_DIR/cmake-configure-ios.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "CMake configure failed (see $LOG_DIR/cmake-configure-ios.log)"

JOBS="$(sysctl -n hw.ncpu 2>/dev/null || echo 4)"
cmake --build "$BUILD" -j "$JOBS" 2>&1 | tee "$LOG_DIR/cmake-build-ios.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "CMake build failed (see $LOG_DIR/cmake-build-ios.log)"

# Every static archive that was built (SDL test helper libs are not needed).
mkdir -p "$VENDOR"
ARCHIVES=()
while IFS= read -r a; do ARCHIVES+=("$a"); done < <(find "$BUILD" -name '*.a' -not -name '*_test.a' -not -path '*/tests/*' | LC_ALL=C sort)
[[ ${#ARCHIVES[@]} -gt 0 ]] || die "no static archives produced in $BUILD"
printf '%s\n' "${ARCHIVES[@]}" > "$LOG_DIR/ios-static-libraries.txt"
for a in "${ARCHIVES[@]}"; do
  archs="$(xcrun lipo -archs "$a")"
  [[ "$archs" == "arm64" ]] || die "$a has architectures '$archs', expected arm64"
done
log "fusing ${#ARCHIVES[@]} archives"
rm -f "$LIB"
xcrun libtool -static -o "$LIB" "${ARCHIVES[@]}" 2>&1 | tee "$LOG_DIR/libtool-ios.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "libtool failed"

# ---- verification ---------------------------------------------------------------
xcrun lipo -info "$LIB" | tee "$LOG_DIR/lipo-ios.log"
[[ "$(xcrun lipo -archs "$LIB")" == "arm64" ]] || die "libpocket2d.a is not arm64-only"

# Platform: must be iOS (not macOS arm64). Check one object member with vtool.
WORK="$SCRATCH_DIR/p2d-members"; rm -rf "$WORK"; mkdir -p "$WORK"
ar t "$LIB" > "$WORK/members.txt"
FIRST="$(grep -m1 '\.o$' "$WORK/members.txt" || true)"
[[ -n "$FIRST" ]] || die "no object members in libpocket2d.a"
( cd "$WORK" && ar x "$LIB" "$FIRST" )
xcrun vtool -show-build "$WORK/$FIRST" > "$WORK/vtool.txt" 2>&1 || true
cat "$WORK/vtool.txt" | tee "$LOG_DIR/vtool-ios.log"
grep -qE 'platform (IOS|2)$' "$WORK/vtool.txt" || die "archive objects are not built for the iOS platform (see $LOG_DIR/vtool-ios.log)"

# Exported symbols (nm output goes to a file: `nm | grep -q` under pipefail
# can fail with SIGPIPE even when the symbol exists).
nm -g "$LIB" > "$LOG_DIR/libpocket2d-symbols.txt" 2>/dev/null || true
miss=0
for sym in PocketRunGame PocketInputPressKey PocketInputReleaseKey PocketInputReleaseAll PocketInputMouseMove \
           PocketInputMouseButton SDL_PushEvent luaL_newstate b2CreateWorld; do
  if grep -qE "[[:space:]]T _${sym}\$" "$LOG_DIR/libpocket2d-symbols.txt"; then
    log "symbol ok: _$sym"
  else
    echo "[build_pocket2d_ios] REQUIRED symbol missing: _$sym" >&2; miss=1
  fi
done
for sym in IMG_Load TTF_Init MIX_Init FT_Init_FreeType; do
  grep -qE "[[:space:]]T _${sym}\$" "$LOG_DIR/libpocket2d-symbols.txt" || warn "optional symbol not found: _$sym (library naming differs?)"
done
[[ "$miss" -eq 0 ]] || die "required symbols missing from libpocket2d.a"
log "OK: $LIB ($(du -h "$LIB" | cut -f1)), iOS arm64, ${#ARCHIVES[@]} archives"
