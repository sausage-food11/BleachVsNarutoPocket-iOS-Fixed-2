#!/usr/bin/env bash
# Validate the finished IPA: structure, iOS arm64 binary, linkage, Info.plist,
# embedded offline tree (byte-for-byte vs the staged manifest) and signing state.
# EXPECT_SIGNED=true makes an unsigned/ad-hoc IPA a failure.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
fail() { echo "[validate_ipa] FAIL: $*" >&2; exit 1; }
[[ -f "$IPA_PATH" ]] || fail "missing $IPA_PATH"
PY="${BVN_VENV}/bin/python"; [[ -x "$PY" ]] || PY=python3

TMP="$SCRATCH_DIR/ipa-check"; rm -rf "$TMP"; mkdir -p "$TMP"
unzip -tq "$IPA_PATH" > "$TMP/zip-test.txt" 2>&1 || fail "IPA is not a valid ZIP: $(cat "$TMP/zip-test.txt")"
unzip -Z1 "$IPA_PATH" > "$TMP/list.txt"
awk 'NR==1' "$TMP/list.txt" | grep -q '^Payload/' || fail "first ZIP entry is not under Payload/"
unzip -q "$IPA_PATH" -d "$TMP/x"
APPS=("$TMP"/x/Payload/*.app)
[[ ${#APPS[@]} -eq 1 && -d "${APPS[0]}" ]] || fail "Payload must contain exactly one .app"
APP="${APPS[0]}"
[[ "$(basename "$APP")" == "$APP_NAME.app" ]] || fail "unexpected app name $(basename "$APP")"
PLIST="$APP/Info.plist"; [[ -f "$PLIST" ]] || fail "Info.plist missing"
pb() { /usr/libexec/PlistBuddy -c "Print :$1" "$PLIST" 2>/dev/null || true; }
BIN="$APP/$(pb CFBundleExecutable)"
[[ -f "$BIN" ]] || fail "executable named in Info.plist ($(pb CFBundleExecutable)) not found"

# 1) Binary: arm64-only, iOS platform
ARCHS="$(xcrun lipo -archs "$BIN")"; echo "architectures: $ARCHS"
[[ "$ARCHS" == "arm64" ]] || fail "binary architectures '$ARCHS', expected exactly arm64"
xcrun vtool -show-build "$BIN" > "$TMP/vtool.txt" 2>&1 || true
grep -qE 'platform (IOS|2)$' "$TMP/vtool.txt" || fail "binary is not built for the iOS platform: $(tr '\n' ' ' < "$TMP/vtool.txt")"
MINOS="$(awk '$1=="minos"{print $2; exit}' "$TMP/vtool.txt")"
# 2) Linkage: system libraries only (everything else is statically linked)
otool -L "$BIN" | awk 'NR>1{print $1}' > "$TMP/links.txt"
BAD="$(grep -v -e '^/usr/lib/' -e '^/System/Library/' "$TMP/links.txt" || true)"
[[ -z "$BAD" ]] || fail "unexpected dynamic libraries: $BAD"
# 3) Info.plist
ORIENT="$(pb UISupportedInterfaceOrientations)"
grep -q LandscapeLeft <<<"$ORIENT" && grep -q LandscapeRight <<<"$ORIENT" || fail "landscape orientations missing"
! grep -q Portrait <<<"$ORIENT" || fail "portrait orientation declared (must be landscape-only)"
[[ "$(pb UIRequiresFullScreen)" =~ ^(true|1)$ ]] || fail "UIRequiresFullScreen not set"
[[ "$(pb UIStatusBarHidden)" =~ ^(true|1)$ ]] || fail "UIStatusBarHidden not set"
[[ "$(pb UIDeviceFamily)" == *1* ]] || fail "UIDeviceFamily lacks iPhone"
BUNDLE_ID="$(pb CFBundleIdentifier)"; [[ -n "$BUNDLE_ID" ]] || fail "CFBundleIdentifier empty"
[[ -f "$APP/Assets.car" ]] || warn "no Assets.car (no app icon compiled)"
# 4) Offline tree: identical to what was staged
"$PY" "$REPO_ROOT/scripts/ios/tree_manifest.py" "$APP/project" > "$TMP/project.json"
"$PY" "$REPO_ROOT/scripts/ios/tree_manifest.py" "$APP/.engine" > "$TMP/engine.json"
"$PY" - "$TMP/project.json" "$REPORT_DIR/stage_project_manifest.json" "$TMP/engine.json" "$REPORT_DIR/stage_engine_manifest.json" <<'PYC' || fail "embedded resources differ from the staged bundle"
import json, sys
for got, want, name in ((sys.argv[1], sys.argv[2], "project"), (sys.argv[3], sys.argv[4], "engine")):
    g, w = json.load(open(got)), json.load(open(want))
    if g["sha256"] != w["sha256"]:
        sys.exit("%s tree mismatch: IPA has %d files, staged %d" % (name, g["files"], w["files"]))
    print("%s tree identical to staged bundle (%d files)" % (name, g["files"]))
PYC
for f in project/game.config project/actions.json project/rendering.config project/scenes/main.scene project/fonts/bvn.ttf \
         project/component_types/BVNGame.lua project/component_types/generated/BVNConfig.lua; do
  [[ -s "$APP/$f" ]] || fail "$f missing inside the IPA"
done
[[ -n "$(ls -A "$APP/.engine/system")" ]] || fail ".engine/system empty inside the IPA"
# 5) Signing state, reported accurately
# codesign -d exits non-zero for unsigned code; the text output is what we classify.
CS_RC=0; codesign -dvv "$APP" > "$TMP/codesign.txt" 2>&1 || CS_RC=$?
if grep -q '^Authority=' "$TMP/codesign.txt"; then
  codesign --verify --strict --deep "$APP" 2>"$TMP/verify.txt" || fail "signature does not verify: $(cat "$TMP/verify.txt")"
  [[ -f "$APP/embedded.mobileprovision" ]] || fail "signed but no embedded.mobileprovision"
  SIGN="signed (identity: $(grep -m1 '^Authority=' "$TMP/codesign.txt" | cut -d= -f2), team $(grep -m1 '^TeamIdentifier=' "$TMP/codesign.txt" | cut -d= -f2))"; SIGNED=true
elif grep -qi 'adhoc' "$TMP/codesign.txt"; then
  SIGN="NOT SIGNED (ad-hoc/linker signature only; cannot be installed as-is)"; SIGNED=false
else
  SIGN="NOT SIGNED (no code signature; must be re-signed before installation)"; SIGNED=false
fi
echo "signing: $SIGN"
if [[ "${EXPECT_SIGNED:-false}" == "true" && "$SIGNED" != "true" ]]; then fail "signing was requested but the IPA is not signed"; fi

"$PY" - "$REPORT_DIR/ipa_validation_report.json" "$IPA_PATH" "$ARCHS" "$MINOS" "$BUNDLE_ID" "$SIGNED" "$SIGN" "$TMP/project.json" "$TMP/engine.json" <<'PYR'
import json, sys, os
out, ipa, archs, minos, bid, signed, sign, pj, ej = sys.argv[1:10]
json.dump({"status": "ok", "ipa": os.path.basename(ipa), "ipa_bytes": os.path.getsize(ipa), "architectures": archs,
           "platform": "iOS", "minos": minos, "bundle_id": bid, "orientation": "landscape-only", "fullscreen": True,
           "status_bar_hidden": True, "signed": signed == "true", "signing": sign,
           "embedded_project": json.load(open(pj)), "embedded_engine": json.load(open(ej))}, open(out, "w"), indent=2)
PYR
echo "[validate_ipa] OK: $(du -h "$IPA_PATH" | cut -f1), arm64/iOS (minos $MINOS), resources identical to stage, $SIGN"
