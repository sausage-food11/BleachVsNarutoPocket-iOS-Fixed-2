# Pocket2D iOS port (BleachVsNarutoPocket)

This folder carries the engine-side changes of the iOS port. They are kept as
a patch + base commit instead of edits inside the engine repository so the
workflow can rebuild the engine from the exact upstream commit and apply the
port deterministically:

- `BASE_COMMIT` — the pocket2d commit the patch was produced against
  (`4d5fd6254c0ac8e7b5aef0b6a604cbd3b0132db1`). The README of the game repo
  requires "commit `63f5c1d` or later"; this is the current upstream HEAD that
  the patch was audited and generated from.
- `patches/0001-ios-arm64-runtime.patch` — additive, guarded changes:
  - root `CMakeLists.txt`: new `POCKET_IOS_RUNTIME` / `POCKET_BUILD_EDITOR`
    options. With `POCKET_IOS_RUNTIME=ON` the editor, imgui, editor app and
    tests are not built, and `src/app/ios` builds the runtime static library
    instead of the desktop `game` executable. Defaults keep desktop behavior
    byte-identical.
  - `thirdparty/CMakeLists.txt`: imgui / imgui test engine / ImGuizmo targets
    only when `POCKET_BUILD_EDITOR` is ON.
  - `cmake/GameEngineSDL.cmake`: iOS branch builds SDL3/SDL_image/SDL_ttf/
    SDL_mixer as **static** libs (one archive for the app), disables WebP
    (no system WebP on iOS; SDL_image uses stb) and vendors FreeType for
    SDL_ttf. SDL versions stay pinned upstream: SDL3 3.4.18, SDL_image 3.4.8,
    SDL_ttf 3.2.2, SDL_mixer 3.2.4, Box2D 3.1.1, vendored Lua 5.4.
  - `cmake/toolchains/ios-arm64.cmake`: iOS 15.0 / arm64 toolchain resolving
    the SDK through `xcrun`.
  - `src/app/ios/`: `pocket2d_runtime_ios` static library (the same sources
    as the desktop `game` target, minus `main.cpp`) exposing the C ABI in
    `PocketVirtualInput.h`: `PocketRunGame` (boots the engine with
    `--project` / `--save-dir`) and the virtual input adapter
    `PocketInputPressKey/ReleaseKey/ReleaseAll/MouseMove/MouseButton`, which
    synthesizes ordinary SDL key/mouse events into SDL's event queue.

Touch input path (unchanged gameplay):
iOS touch events → TouchOverlayView (per-finger state machine) →
VirtualKeys → PocketInput* (SDL_PushEvent) → engine SDL_PollEvent →
`Input::ProcessEvent` → ActionMap → Lua `BVNInput` reading the original
player-1 keys (`actions.json`: A/D/W/S, J/K/L/U/I/O). Desktop keyboards are
untouched; the engine's focus-loss reset plus `PocketInputReleaseAll()`
prevent stuck input.

To regenerate the patch after changing engine code: edit a checkout at
`BASE_COMMIT`, `git add -N <new files>`, `git diff > 0001-ios-arm64-runtime.patch`,
and bump `BASE_COMMIT` if the base moved.