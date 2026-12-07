#!/usr/bin/env bash
# Package the embedded .app into an IPA, UNSIGNED or SIGNED.
#
#  Unsigned (no signing secrets): IPA is labelled unsigned and cannot be installed
#     until re-signed (Sideloadly/AltStore/Xcode, see docs/ios-sideload.md).
#  Signed: set the secrets IOS_SIGNING_CERTIFICATE_P12_BASE64 and
#     IOS_PROVISIONING_PROFILE_BASE64 (+ IOS_SIGNING_CERTIFICATE_PASSWORD).
#     Optional: IOS_SIGNING_IDENTITY (auto-detected if absent), IOS_BUNDLE_ID.
#     The ALREADY EMBEDDED .app is signed in place with codesign, so the staged
#     resources cannot be dropped by a rebuild. Any signing error fails the job.
set -euo pipefail
# shellcheck source=env.sh
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
[[ -d "$APP_PATH/project" && -d "$APP_PATH/.engine" ]] || die "$APP_PATH has no embedded project/.engine (run build_app.sh)"

P12_B64="${IOS_SIGNING_CERTIFICATE_P12_BASE64:-}"
PROFILE_B64="${IOS_PROVISIONING_PROFILE_BASE64:-}"
P12_PASS="${IOS_SIGNING_CERTIFICATE_PASSWORD:-}"
IDENTITY="${IOS_SIGNING_IDENTITY:-}"
OUT_STATE="unsigned"

make_ipa() {
  local payload="$SCRATCH_DIR/ipa-payload"
  rm -rf "$payload"; mkdir -p "$payload/Payload" "$OUT_DIR"
  cp -R "$APP_PATH" "$payload/Payload/"
  rm -f "$IPA_PATH"
  ( cd "$payload" && /usr/bin/zip -qry -X "$IPA_PATH" Payload )
  [[ -s "$IPA_PATH" ]] || die "IPA was not written"
}

if [[ -n "$P12_B64" || -n "$PROFILE_B64" ]]; then
  [[ -n "$P12_B64" && -n "$PROFILE_B64" ]] \
    || die "signing is half-configured: both IOS_SIGNING_CERTIFICATE_P12_BASE64 and IOS_PROVISIONING_PROFILE_BASE64 are required (refusing to silently build unsigned)"
  log "SIGNED mode"
  KEYCHAIN="$SCRATCH_DIR/signing.keychain-db"
  KEYCHAIN_PASS="$(openssl rand -base64 24)"
  CERT="$SCRATCH_DIR/cert.p12"; PROFILE="$SCRATCH_DIR/profile.mobileprovision"
  PROFILE_PLIST="$SCRATCH_DIR/profile.plist"; ENT="$SCRATCH_DIR/entitlements.plist"
  cleanup() { security delete-keychain "$KEYCHAIN" >/dev/null 2>&1 || true; rm -f "$CERT" "$PROFILE" "$PROFILE_PLIST" "$ENT"; }
  trap cleanup EXIT

  printf '%s' "$P12_B64" | base64 --decode > "$CERT"
  printf '%s' "$PROFILE_B64" | base64 --decode > "$PROFILE"
  security create-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
  security set-keychain-settings -lut 21600 "$KEYCHAIN"
  security unlock-keychain -p "$KEYCHAIN_PASS" "$KEYCHAIN"
  security import "$CERT" -P "$P12_PASS" -A -t cert -f pkcs12 -k "$KEYCHAIN"
  security list-keychains -d user -s "$KEYCHAIN" $(security list-keychains -d user | tr -d '"')
  security set-key-partition-list -S apple-tool:,apple: -k "$KEYCHAIN_PASS" "$KEYCHAIN" >/dev/null

  if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning "$KEYCHAIN" | awk '/^ *1\)/{print $2}')"
    [[ -n "$IDENTITY" ]] || die "no valid code-signing identity in the imported .p12 (wrong password, expired or revoked certificate?)"
    log "using identity $IDENTITY"
  fi

  security cms -D -i "$PROFILE" > "$PROFILE_PLIST" || die "cannot decode the provisioning profile (not a .mobileprovision?)"
  INFO="$APP_PATH/Info.plist"
  BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO")"
  # Validate profile: expiry, bundle id, certificate membership; extract entitlements.
  python3 - "$PROFILE_PLIST" "$ENT" "$BUNDLE_ID" "$IDENTITY" "$KEYCHAIN" "${IOS_BUNDLE_ID:-}" <<'PY' | tee "$LOG_DIR/profile-check.log"
import plistlib, sys, hashlib, subprocess, datetime
prof_path, ent_path, bundle_id, ident, keychain, override = sys.argv[1:7]
prof = plistlib.load(open(prof_path, "rb"))
now = datetime.datetime.now(datetime.timezone.utc)
exp = prof["ExpirationDate"]
if exp.tzinfo is None: exp = exp.replace(tzinfo=datetime.timezone.utc)
if exp < now: sys.exit("ERROR: provisioning profile expired on %s" % exp)
ent = prof["Entitlements"]
app_id = ent["application-identifier"]; team = prof["TeamIdentifier"][0]
pattern = app_id.split(".", 1)[1]
target = override or bundle_id
ok = pattern == "*" or pattern == target or (pattern.endswith("*") and target.startswith(pattern[:-1]))
if not ok:
    sys.exit("ERROR: profile app id '%s' does not match bundle id '%s'. Create a profile for that id or set IOS_BUNDLE_ID to match." % (app_id, target))
# The signing certificate must be listed in the profile, or installation fails on device.
pem = subprocess.run(["security", "find-certificate", "-a", "-Z", keychain], capture_output=True, text=True).stdout
hashes = {l.split()[-1].upper() for l in pem.splitlines() if l.startswith("SHA-1 hash:")}
prof_hashes = {hashlib.sha1(c).hexdigest().upper() for c in prof["DeveloperCertificates"]}
if ident.upper() in hashes and not (hashes & prof_hashes):
    sys.exit("ERROR: the signing certificate is not included in the provisioning profile")
plistlib.dump(ent, open(ent_path, "wb"))
kind = "development" if ent.get("get-task-allow") else ("enterprise" if prof.get("ProvisionsAllDevices") else "ad-hoc/distribution")
print("profile: %s | team %s | app id %s | %s | expires %s | devices %d" % (prof["Name"], team, app_id, kind, exp.date(), len(prof.get("ProvisionedDevices", []))))
print("TEAM=%s" % team)
if override and override != bundle_id: print("OVERRIDE_BUNDLE_ID=%s" % override)
PY
  [[ "${PIPESTATUS[0]}" -eq 0 ]] || die "provisioning profile check failed (see $LOG_DIR/profile-check.log)"
  if [[ -n "${IOS_BUNDLE_ID:-}" && "${IOS_BUNDLE_ID}" != "$BUNDLE_ID" ]]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $IOS_BUNDLE_ID" "$INFO"
    log "bundle id rewritten to $IOS_BUNDLE_ID"
  fi
  rm -rf "$APP_PATH/_CodeSignature"
  cp "$PROFILE" "$APP_PATH/embedded.mobileprovision"
  codesign --force --sign "$IDENTITY" --keychain "$KEYCHAIN" --entitlements "$ENT" \
    --timestamp=none --generate-entitlement-der "$APP_PATH" 2>&1 | tee "$LOG_DIR/codesign.log"
  [[ "${PIPESTATUS[0]}" -eq 0 ]] || die "codesign failed (see $LOG_DIR/codesign.log)"
  codesign --verify --strict --deep --verbose=2 "$APP_PATH" 2>&1 | tee "$LOG_DIR/codesign-verify.log"
  [[ "${PIPESTATUS[0]}" -eq 0 ]] || die "codesign verification failed (see $LOG_DIR/codesign-verify.log)"
  codesign -dvv "$APP_PATH" > "$LOG_DIR/codesign-details.log" 2>&1
  OUT_STATE="signed"
else
  log "UNSIGNED mode (no signing secrets): the IPA must be re-signed before installing"
fi

make_ipa
log "wrote $IPA_PATH ($(du -h "$IPA_PATH" | cut -f1)), state: $OUT_STATE"
echo "$OUT_STATE" > "$REPORT_DIR/signing_state.txt"
[[ -n "${GITHUB_OUTPUT:-}" ]] && echo "signing=$OUT_STATE" >> "$GITHUB_OUTPUT"
exit 0
