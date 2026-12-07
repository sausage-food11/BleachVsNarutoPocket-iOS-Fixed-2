# iOS port audit — bleach-vs-naruto-pocket + pocket2d (December 2026)

Audit performed against the actual sources (cloned and read in full where
relevant), not assumptions.

## Repositories and pinned versions

| Item | Value (verified) |
| --- | --- |
| Game repo | `qiulinfan/bleach-vs-naruto-pocket` @ `51ee1e6923a671d9977ba60f8ea1db8d0b7eaa7d` |
| Engine repo | `qiulinfan/pocket2d` @ `4d5fd6254c0ac8e7b5aef0b6a604cbd3b0132db1` (README requires ≥ `63f5c1d`) |
| Submodule `external/TagAssets` | `5DPLAY-Game-Studio/BleachVsNaruto_TagAssets` @ `29dcdc2d2aa290eee2d12feb70bbc00bec0af84f` (117 MB, plain git, **no LFS** — SWFs are real files) |
| Submodule `external/BleachVsNaruto` | `5DPLAY-Game-Studio/BleachVsNaruto` @ `891f5776dbdf3cbf40919e27aa8d6e77a5f66c97` (7.3 MB AS3 kernel + configs) |
| Submodule `external/FlashSrc` | `5DPLAY-Game-Studio/BleachVsNaruto_FlashSrc` @ `4d8174bb51009ca62a477bd7dd62f50a7f3ab049` (183 MB XFL/SWF sources) |

`.gitmodules` lists exactly those three submodules; the workflow checks them
out recursively at the pinned SHAs — no guessed URLs or commits.

## Engine (pocket2d) — verified facts

- **SDL version: SDL3, confirmed** — `cmake/GameEngineSDL.cmake` pins
  SDL3 `release-3.4.18`, SDL_image `3.4.8`, SDL_ttf `3.2.2`, SDL_mixer
  `3.2.4` via FetchContent. Not SDL2, not SDL1.
- **Rendering**: SDL3 renderer abstraction (`SDLRenderHelper`), created by
  `Engine::InitializeRuntime` with
  `SDL_WINDOW_HIGH_PIXEL_DENSITY | SDL_WINDOW_HIDDEN | SDL_WINDOW_RESIZABLE`.
  On iOS, SDL3's Metal backend handles this; fixed 1280×720 logical
  resolution from `rendering.config`, game ticks 60 Hz fixed step with
  interpolation and frame-budget pacing in `Engine::GameLoop` (verified in
  `src/engine/core/Engine.cpp`).
- **Lua runtime**: vendored Lua 5.x in `thirdparty/Lua` (lua.c/luac.c
  excluded), deterministic math via `pocket_lua_user.h`, LuaBridge
  (header-only) bindings. Game logic is Lua (`component_types/*.lua`).
- **Box2D**: yes — Box2D 3.1.1 (`cmake/GameEngineBox2D.cmake`) + openlibm
  0.8.8 for deterministic floats.
- **CMake**: ≥ 3.30, C++26 (`CMAKE_CXX_STANDARD 26`, MSVC special-cased).
  Toolchains shipped upstream: linux-x86_64, llvm-mingw — **no iOS toolchain
  existed; the port adds `cmake/toolchains/ios-arm64.cmake`**.
- **Threading**: `TaskExecutor`, netplay pump, agent worker processes; the
  game loop itself runs on the calling thread. The iOS app runs it on the
  **main thread** under `UIApplicationMain`: SDL3's UIKit backend creates its
  window on the calling thread (UIKit objects must be main-thread), and
  `UIKit_PumpEvents` (invoked by the engine's `SDL_PollEvent`) spins the main
  run loop, so touch/timers/notifications keep flowing — the standard
  SDL-on-iOS integration (verified against SDL3 `src/video/uikit` sources).
- **Window management**: engine creates its own SDL window; on iOS the SDL3
  UIKit backend attaches it to the app's key window — the iOS host therefore
  uses `UIApplicationMain` and does **not** replace any engine code.
- **Input**: `Input::ProcessEvent(const SDL_Event&)` is the single funnel for
  keyboard/mouse events; `ActionMap` maps scancodes to named actions from
  `actions.json`. Held state is sampled once per frame from
  `SDL_GetKeyboardState` **OR**ed with the injected-event state machine, so
  synthetic (touch) key events drive held keys correctly. Focus-loss events
  reset all key/mouse state (stuck-input protection, already in engine).
- **Filesystem/saves**: `ResourcePath::SetResourcesRootPath(project)`;
  saves resolve through `POCKET_SAVE_ROOT` (set by `--save-dir`); the engine
  resolves `.engine/` relative to the **working directory** — the iOS host
  `chdir`s to the bundle Resources folder where `.engine/system` is embedded.
- **Editor separation**: editor (`src/editor`, `src/app/editor`, imgui,
  ImGuizmo, ImGui Test Engine) is fully separate targets; the runtime
  (`engine_runtime` + `src/app/runtime`) does not link imgui. The port's
  `POCKET_BUILD_EDITOR=OFF` path removes them from the iOS build without
  touching runtime code.
- **No absolute Windows/macOS paths** in game runtime paths: resources are
  resolved relative to the project root; Lua loads character scripts through
  `Application.GetProjectDirectory()`.

## Game (bleach-vs-naruto-pocket) — verified facts

- **Input mapping (actions.json, read from source)** — Player 1 exactly as
  the reference: Left **A**, Right **D**, Up **W**, Down/Guard **S**, Attack
  **J**, Jump **K**, Dash **L**, Skill **U**, Ultimate **I**, Assist/Burst
  **O**; confirm Return/Space, back Escape/Backspace. Player 2 arrows +
  keypad. `BVNInput.lua` implements the original predicates: S+J, W+J,
  U/S+U/W+U, I/W+I/S+I, J+K wankai (attack+jump held), direction+attack/skill
  throws, ghost step (S+L / W+L), 6-tick press buffer. **No combo, script,
  character or rule was modified by the port** — touch only synthesizes the
  same key events.
- **Modes preserved**: arcade ladders, versus, CPU, CPU vs CPU, training,
  team 3v3, MUSOU, NET PLAY (LAN/virtual LAN/codes/rooms), rollback. All
  offline modes need no network; NET PLAY stays available but room-code text
  entry is impractical on touch (documented limitation).
- **Asset pipeline (README + tool sources)**: converters read
  `external/TagAssets/shared/assets/assets` (60 fighter SWFs incl. ZWS/LZMA
  variants, maps, faces, fonts, sounds),
  `external/BleachVsNaruto/shared/assets/assets/config` (fighter.json,
  assist.json, map.json, select.xml, musou), `external/FlashSrc/SRC_XFL`
  (effect, ui, #swc/sound). Order per README: `convert_bvn.py` →
  `convert_maps.py` → `convert_effects.py` → `convert_ui.py` →
  `convert_musou_ui.py` (musou runs after maps: it cuts the faces maps
  converted). FFDec is invoked as `~/.local/share/ffdec/ffdec-run` with
  `-config autoDeobfuscate=1,simplifyExpressions=1`; needs Java, FFDec,
  Python + Pillow + NumPy. Outputs: `data/bvn/BVNF_*.lua`,
  `images/bvn/**`, `audio/bvn/**`, `component_types/generated/{BVNMaps,
  BVNConfig,BVNFxData,BVNMusouConfig,BVNUIData}.lua`, `data/bvn/ui/*.lua`.
- **App icon**: `game.config` `package_icon` =
  `external/BleachVsNaruto/SHELL_Pc/lib/icon/512x512.png` (verified present) —
  the IPA app icon is generated from this **original asset**, no self-drawn
  art anywhere.
- **Save data**: `BVNSaveSlot`/`BVNSettings` write through the engine save
  root; the iOS app points `--save-dir` at `Documents/BleachVsNarutoPocket`
  (Application Support class). The bundle itself is never written.

## What the port adds (nothing else changes)

1. Engine: additive CMake options + iOS toolchain + `src/app/ios` static
   library with the C input-adapter ABI (patch:
   `ios-port/pocket2d/patches/0001-ios-arm64-runtime.patch`).
2. iOS host app (`ios/`): UIKit `UIApplicationMain`, landscape-locked
   fullscreen window, status bar hidden, safe-area-aware touch overlay,
   multi-touch virtual controller, offline bundle embedded in the IPA.
3. CI (`.github/workflows/build-ios.yml`): full convert → build → package →
   validate pipeline on `macos-15`, artifacts `BleachVsNarutoPocket-iOS-IPA`.

## Not verified in this environment (stated honestly)

- The iOS toolchain (Xcode/clang for iphoneos) does not exist on Linux, so
  **no IPA was compiled here**; the workflow must be run once on GitHub
  Actions (push to `main` or *Run workflow*) — that is its designed purpose.
- **60 FPS on iPhone XS Max is a target, not a measured result.** The engine
  paces 60 Hz logic ticks and paces frames by `max_fps`/vsync; an FPS/frame
  time overlay exists (`game.config` `show_fps`). Device benchmarking
  (menu, 1v1, heavy-effects, Team Battle/MUSOU) is a checklist item in
  `docs/ios-checklist.md`, to be done on real hardware after sideloading.
- Mouse-coordinate scaling for the MUSOU map through synthesized touch is
  best-effort (`contentScaleFactor`, overridable via `POCKET_TOUCH_MOUSE_SCALE`)
  and needs on-device confirmation.