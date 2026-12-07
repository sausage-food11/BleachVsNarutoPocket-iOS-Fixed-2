# Build status (updated 2026-12-07)

Nothing below is marked tested unless evidence exists. **No macOS/Xcode build and no GitHub Actions run has happened for these changes.**

## Verified (evidence: commands run in a Linux sandbox)
- Shell syntax of all scripts (`bash -n`); Python compiles; workflow and `project.yml` parse as YAML; Info.plist is landscape-only/fullscreen/status-bar-hidden (`scripts/ios/validate_repository.sh` passes).
- `fetch_dependencies.sh` + `preflight.sh --ci` tested offline with local fake upstream repos starting from the broken state (plain directories / no gitlinks): dependencies fetched at pinned SHAs, stale `external/` replaced, preflight passes, `.gitmodules` presence is rejected.
- `validate_assets.py` on a synthetic tree: accepts a healthy tree; rejects Git-LFS-pointer SWFs, missing source dirs, a missing generated fight script and a corrupt PNG.
- GitHub runner facts (web): `macos-14` retired 2026-11-02; `macos-15` is arm64 with Xcode 16.x.

## Built successfully
- Nothing yet.

## Tested on simulator
- Nothing.

## Tested on a physical iPhone XS Max
- Nothing.

## Not yet tested / unverifiable here
- The pinned SHAs in `ios-port/dependencies.lock` (copied from the repo's own `docs/ios-audit.md`; `fetch_dependencies.sh` falls back to the default branch and records it in `build-reports/dependencies.txt`).
- That `0001-ios-arm64-runtime.patch` applies to Pocket2D `4d5fd62…` (`fetch_pocket2d.sh` runs `git apply --check` first).
- FFDec 26.2.1 download URL; checksum is logged on first run, pin it in `ios-port/ffdec.sha256`.
- Engine compiles with Apple clang (C++26 → C++23 fallback), links on iOS, framework list in `project.yml` is sufficient.
- Obj-C++ compiles (fixes were made by reading, not compiling).
- SDL3 running under a custom `UIApplicationMain` (no SDL lifecycle events), touch overlay placement, audio, performance, mouse scale on MUSOU map.
- Signed mode (needs your certificate and profile).
