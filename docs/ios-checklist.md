# iOS port checklist

Marked **[auto]** when the GitHub Actions pipeline enforces it, **[device]**
when it can only be confirmed on a real iPhone XS Max after sideloading.

## Build & binary

- [auto] Xcode build succeeds on the macOS runner (`xcodebuild` log artifact).
- [auto] Binary is iOS **arm64** Mach-O with `LC_BUILD_VERSION` platform 2
  (`validate_ipa.sh` checks `lipo -archs` + platform).
- [auto] No macOS framework/dylib linkage (`otool -L` whitelist check).
- [auto] All native dependencies (SDL3 3.4.18, SDL_image, SDL_ttf, SDL_mixer,
  Box2D 3.1.1, Lua, openlibm) built from source for iOS arm64 as static
  libs — nothing macOS-linked, no prebuilt host binaries.
- [auto] Editor/imgui excluded from the iOS runtime build
  (`POCKET_BUILD_EDITOR=OFF`), runtime code untouched.

## App configuration

- [auto] Info.plist declares landscape-only orientations,
  `UIRequiresFullScreen=YES`, `UIStatusBarHidden=YES`,
  `UIViewControllerBasedStatusBarAppearance=NO`.
- [device] Status bar hidden at runtime; notch/safe areas handled — controls
  laid out from `safeAreaInsets`, HUD never cropped (game renders 1280×720
  letterbox-scaled by SDL).
- [auto] App icon generated from the original game asset
  (`external/BleachVsNaruto/SHELL_Pc/lib/icon/512x512.png`).

## IPA structure & offline bundle

- [auto] IPA contains `Payload/BleachVsNarutoPocket.app` with the executable,
  Info.plist, embedded `project/` (game.config, actions.json, all converted
  Lua/PNG/WAV/MP3/TTF) and `.engine/system`.
- [auto] Counts validated against the source roster (no fixed thresholds): fight scripts, frames, audio
  files, font `fonts/bvn.ttf`, MUSOU UI, HUD, UI movies.
- [auto] No runtime downloads: game starts with `--project` pointing inside
  the bundle; saves go to `Documents/BleachVsNarutoPocket`.
- [device] Airplane-mode launch reaches the title screen and a full battle
  (proves offline operation end to end).

## Input (touch)

- [auto] Input adapter synthesizes the exact `actions.json` bindings
  (A/D/W/S/J/K/L/U/I/O + ESC); no combo/logic code modified — `BVNInput.lua`
  and all Lua scripts are byte-identical to upstream.
- [device] D-pad 4 directions; Attack/Jump/Dash/Skill/Ultimate/Assist
  buttons; ESC back/pause.
- [device] Combos through touch: S+J, W+J, U/S+U/W+U, I/W+I/S+I, J+K
  wankai, direction+attack/skill throws, ghost steps.
- [device] Multi-touch: move + attack/skill/jump simultaneously, attack+J+K,
  guard held + other buttons; per-finger pressed/released independence.
- [device] No stuck input: finger lift off-button, slide between D-pad
  cells, control-center swipe, incoming call, backgrounding/resume, rotation.
- [device] MUSOU world map usable through the mouse-emulation zone
  (tap/drag); coordinate scale confirmed (tune `POCKET_TOUCH_MOUSE_SCALE`
  if needed).

## Gameplay & performance

- [device] Menu → select → 1v1 → rounds → winner flow works with touch.
- [device] Team Battle (3v3), MUSOU mission, training, versus modes.
- [device] FPS/frame-time measured with the engine overlay (`show_fps`):
  menu, 1v1, heavy-effects ultimate exchange, Team Battle/MUSOU. **60 FPS is
  a target until benchmarked on the real XS Max — do not claim it before
  that.** Gameplay speed stays tick-based (fixed 60 Hz logic) regardless of
  render FPS; no effects were removed to chase FPS.
- [device] Audio (BGM + effects) plays; volume options persist.

## CI / delivery

- [auto] Workflow triggers: push to `main`, `workflow_dispatch`, tags `v*`.
- [auto] Submodules checked out recursively at pinned SHAs; converter
  failures abort the build with logs (no silent skips, no fake IPA).
- [auto] Build logs, asset conversion report, IPA validation report, commit
  hashes and submodule SHAs uploaded as artifacts.
- [auto] Unsigned IPA when no secrets; signed IPA when the four signing
  secrets exist (never hardcoded).
- [auto] Artifact names: `BleachVsNarutoPocket-iOS-IPA` (+ logs/reports).
- [manual] First run: watch the workflow log, fix root causes, re-run until
  green; then sideload per `docs/ios-sideload.md` and complete the [device]
  items above.