#!/usr/bin/env bash
# Generate the Xcode project (XcodeGen), build the iOS app (arm64, Release,
# unsigned) and embed the offline game bundle. Signing is done afterwards by
# package_ipa.sh on THIS embedded .app (it never rebuilds, so the embedded
# resources can not be lost).
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
[[ -s "$REPO_ROOT/ios/Vendor/libpocket2d.a" ]] || die "ios/Vendor/libpocket2d.a missing (run build_pocket2d_ios.sh)"
[[ -d "$STAGE_DIR/project" && -d "$STAGE_DIR/.engine" ]] || die "staged bundle missing at $STAGE_DIR (run stage_project.sh)"
require_cmd xcodegen; require_cmd xcodebuild

# Keep the app's copy of the input ABI identical to the engine's.
SRC_H="$POCKET2D_DIR/src/app/ios/PocketVirtualInput.h"
DST_H="$REPO_ROOT/ios/Sources/Touch/PocketVirtualInput.h"
if ! cmp -s "$SRC_H" "$DST_H"; then warn "app PocketVirtualInput.h differed from the engine's; synchronising"; cp "$SRC_H" "$DST_H"; fi

# App icon from the ORIGINAL game icon (package_icon in game.config).
ICON_SRC="$REPO_ROOT/external/BleachVsNaruto/SHELL_Pc/lib/icon/512x512.png"
APPICON="$REPO_ROOT/ios/Resources/Assets.xcassets/AppIcon.appiconset"
mkdir -p "$APPICON"
if [[ -f "$ICON_SRC" ]]; then
  for px in 40 80 120 180; do sips -z "$px" "$px" "$ICON_SRC" --out "$APPICON/icon-$px.png" >/dev/null; done
  cat > "$APPICON/Contents.json" <<'JSON'
{
  "images" : [
    { "idiom" : "iphone", "size" : "20x20", "scale" : "2x", "filename" : "icon-40.png" },
    { "idiom" : "iphone", "size" : "20x20", "scale" : "3x", "filename" : "icon-80.png" },
    { "idiom" : "iphone", "size" : "29x29", "scale" : "2x", "filename" : "icon-80.png" },
    { "idiom" : "iphone", "size" : "29x29", "scale" : "3x", "filename" : "icon-120.png" },
    { "idiom" : "iphone", "size" : "40x40", "scale" : "2x", "filename" : "icon-80.png" },
    { "idiom" : "iphone", "size" : "40x40", "scale" : "3x", "filename" : "icon-120.png" },
    { "idiom" : "iphone", "size" : "60x60", "scale" : "2x", "filename" : "icon-120.png" },
    { "idiom" : "iphone", "size" : "60x60", "scale" : "3x", "filename" : "icon-180.png" }
  ],
  "info" : { "author" : "xcodegen", "version" : 1 }
}
JSON
  log "app icon generated from the original 512x512 game icon"
else
  warn "original icon not found ($ICON_SRC): the app gets an empty icon set"
fi

cd "$REPO_ROOT/ios"
xcodegen generate 2>&1 | tee "$LOG_DIR/xcodegen.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "xcodegen failed (see $LOG_DIR/xcodegen.log)"

rm -rf "$APP_BUILD_DIR"
xcodebuild -project "$APP_NAME.xcodeproj" -scheme "$APP_NAME" \
  -configuration Release -sdk iphoneos -derivedDataPath "$APP_BUILD_DIR" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  ONLY_ACTIVE_ARCH=NO ARCHS=arm64 \
  build 2>&1 | tee "$LOG_DIR/xcodebuild-unsigned.log"
[[ "${PIPESTATUS[0]}" -eq 0 ]] || die "xcodebuild failed (see $LOG_DIR/xcodebuild-unsigned.log)"
[[ -d "$APP_PATH" ]] || die "app bundle not found at $APP_PATH"

# Embed the offline bundle (project + engine system resources).
rm -rf "$APP_PATH/project" "$APP_PATH/.engine"
cp -R "$STAGE_DIR/project" "$APP_PATH/project"
cp -R "$STAGE_DIR/.engine" "$APP_PATH/.engine"
log "OK: $APP_PATH ($(du -sh "$APP_PATH" | cut -f1))"
