# 死神VS火影 Pocket — iOS build (GitHub Actions, no Mac needed)

Port of the Pocket2D game (5DPLAY *Bleach vs Naruto*) to iOS arm64 (iPhone XS Max, iOS 18, landscape, fullscreen, multi-touch, offline). The original game's README is `README-GAME.md`. Honest state: see `BUILD_STATUS.md` (not yet built on CI) and `AUDIT_REPORT.md`.

## Dependencies
Game assets come from three repositories (`external/TagAssets`, `external/BleachVsNaruto`, `external/FlashSrc`) that **CI downloads automatically** at the commits pinned in `ios-port/dependencies.lock` (`scripts/ios/fetch_dependencies.sh`). No submodules, nothing to repair by hand. The engine (Pocket2D) is fetched at the commit in `ios-port/pocket2d/BASE_COMMIT` and patched by `ios-port/pocket2d/patches/`. Tools (CMake, Ninja, XcodeGen, Java, FFDec, Python venv) are installed by `scripts/ios/setup_tools.sh`.

## Setup (once)
1. Delete the old `.gitmodules` file and any `external/` folder from your repository (the new files do this for you if you copy this whole folder over it).
2. Copy the contents of `BleachVsNarutoPocket-iOS-Fixed` into the repo root, then:
```bash
git add -A
git commit -m "Fix iOS build pipeline"
git push origin main
```
3. The push starts the build. Nothing else is manual.

## Build
Pushing to `main` starts **Build iOS IPA**; or Actions → Build iOS IPA → Run workflow. Pipeline: preflight → tools → convert assets → validate → engine (iOS arm64) → stage offline bundle → app → package → validate IPA. Download the artifact from the run page:
- `BleachVsNarutoPocket-UNSIGNED-IPA` (default; re-sign with Sideloadly/AltStore, see `docs/ios-sideload.md`)
- `BleachVsNarutoPocket-signed-IPA` (when signing secrets exist)
- `BleachVsNarutoPocket-build-logs` (always)

## Signing secrets (Settings → Secrets → Actions)
`IOS_SIGNING_CERTIFICATE_P12_BASE64`, `IOS_PROVISIONING_PROFILE_BASE64`, `IOS_SIGNING_CERTIFICATE_PASSWORD`; optional `IOS_SIGNING_IDENTITY`, `IOS_BUNDLE_ID`. Create base64 on Windows PowerShell: `[Convert]::ToBase64String([IO.File]::ReadAllBytes("cert.p12"))`. Signing needs an Apple Developer account/profile that includes your iPhone's UDID.

## Test on iPhone XS Max
Install the signed/re-signed IPA, trust the profile (Settings → General → VPN & Device Management), enable airplane mode, launch; check title → fight; touch controls per `docs/touch-mapping.md`.

## Troubleshooting
`docs/TROUBLESHOOTING.md`. Scripts: `scripts/ios/` (`env.sh` shared paths; `preflight.sh`, `validate_repository.sh`, `fetch_dependencies.sh`, `setup_tools.sh`, `convert_assets.sh`, `validate_assets.sh/.py`, `fetch_pocket2d.sh`, `build_pocket2d_ios.sh`, `stage_project.sh`, `build_app.sh`, `package_ipa.sh`, `validate_ipa.sh`, `write_build_info.sh`).
