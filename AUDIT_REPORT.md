# Audit report — BleachVsNarutoPocket-iOS-source (December 2026)

Method: every file in the uploaded ZIP was read. The ZIP has **no `.git` directory**, so the real Git index of your GitHub repo could not be inspected; findings about Git come from the ZIP contents plus the error message you quoted. Upstream repos could only be spot-checked via web fetch (TagAssets exists, default branch `master`, top-level `shared/`).

## Blocking problems found (each fixed unless noted)

| # | Area | Problem | Fix |
| - | --- | --- | --- |
| 1 | Runner | Workflow used `macos-14`, **retired 2026-11-02**. | `macos-15` (Xcode 16.x). |
| 2 | Git | `.gitmodules` lists 3 paths, but a ZIP/checkout has no `external/` and no mode-160000 entries; the "not registered as a Git submodule" error is exactly that. `.gitmodules` alone cannot create gitlinks. (The check producing that message is not in this ZIP's scripts, so your GitHub copy differs.) | `ios-port/dependencies.lock` + `repair_submodules.sh` (creates real gitlinks) + `verify_submodules.sh`. Tested offline. |
| 3 | Env | Workflow never set `BVN_DIR`, and `build_app.sh` needed `STAGE_DIR`/`REPO_ROOT` that its step did not pass: convert, validate, stage, build, build-info all aborted at once. | `scripts/ios/env.sh` derives every path; all scripts source it. |
| 4 | Converters | `convert_bvn.py` printed "failed N" but exited 0, so an IPA could ship missing characters. FFDec stderr was discarded. | Non-zero exit, stderr surfaced, `FFDEC_RUN` override. |
| 5 | Validation | Arbitrary thresholds (≥80 scripts, ≥60 dirs, ≥10000 PNG, ≥100 audio); `images/bvn` dir count wrong for nested `xb/`. | `validate_assets.py` derives expectations from the source roster, copied-dir counts, maps, PNG decodability. |
| 6 | Hard-coded path | `convert_assets.sh` assumed `fighter/ichigo.swf`. | Roster + SWF magic check. |
| 7 | Signing | Signed path rebuilt the app with `xcodebuild`, which discarded the embedded `project/.engine`; comment said "re-embed" but nothing did; `codesign … \|\| true` hid failures; no verification; profile never checked. | Sign the embedded `.app` in place; profile/cert/bundle-id checks; `codesign --verify`; no `\|\| true`; half-configured secrets fail. |
| 8 | Shell | `nm \| grep -q` under `pipefail` fails spuriously (SIGPIPE). `unzip -qtq -d` does not extract, so IPA checks read an empty dir. | Output to files; `unzip -tq` then extract. |
| 9 | iOS code | `TouchOverlayView.mm` used `BvnTouchPhase` before its declaration (compile error). | Moved. |
| 10 | iOS code | `effectiveGeometry` is iOS 16+ with deployment target 15. | `@available` guard. |
| 11 | iOS code | Single-finger diagonals impossible (D-pad picked the nearest of 4 cells). | 8-way D-pad region. |
| 12 | XcodeGen | `sdk:` given a YAML list (invalid); `zlib.tbd` does not exist; missing frameworks SDL3 needs (CoreHaptics, ImageIO, CoreMedia, UTType…); bogus `INFOPLIST_KEY_UIRequiredFullScreen`. | One entry each, `libz.tbd`, `libiconv.tbd`, superset of frameworks. |
| 13 | Cache | Key ignored dependency SHAs; `.cache/convert` cached without need. | Key = tools + lock + run id with prefix restore; caches final outputs only; saved even after failure so conversion resumes. |
| 14 | Memory | `CONVERT_JOBS=6` on a 3-core/7 GB runner with a JVM per call. | Default = CPU count; `-Xmx1536m`. |
| 15 | Pillow | `fromarray(arr, "RGBA")` mode arg is deprecated. | Removed (same result). |
| 16 | Docs | Stale claims (macos-14, thresholds, README-IPHONE). | Updated/removed. |

## Not fixable from here (runtime risks)
- SDL3 normally owns the iOS app lifecycle; this app uses its own `UIApplicationMain` and runs the engine inside a main-queue block. Background/foreground SDL events may not fire; the overlay releases input itself. Needs device testing.
- Engine may require C++26 features; patch falls back to C++23.
- Disk/memory limits of standard macOS runners are unmeasured.
- Unsigned IPA cannot be installed without re-signing.
