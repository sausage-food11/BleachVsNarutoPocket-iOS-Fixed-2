# Troubleshooting

| Symptom | Cause / fix |
| --- | --- |
| `.gitmodules still exists` | Delete `.gitmodules` (dependencies are no longer submodules). |
| `pinned commit ... not available` warning | A SHA in `ios-port/dependencies.lock` is gone upstream; CI used the default branch instead (recorded in `build-reports/dependencies.txt`). Put the new SHA in the lock to re-pin. |
| Job never starts / "no runner" | `macos-14` is retired (2026-11-02). The workflow uses `macos-15`. |
| `is not a valid SWF ... Git LFS pointer` | TagAssets checkout is incomplete. Re-run; see `build-reports/dependencies.txt` for the fetched commits. |
| `cannot download FFDec` | Wrong `FFDEC_VERSION` or release asset name. Check https://github.com/jindrapetrik/jpexs-decompiler/releases and change the env in the workflow. |
| Conversion killed / out of memory | Lower `CONVERT_JOBS` (default = CPU count) or use a larger runner. |
| `ios patch does not apply to <sha>` | Engine moved. Regenerate the patch (see `ios-port/README.md`) and update `BASE_COMMIT`. |
| CMake error about C++26 | The patch falls back to C++23 when the compiler lacks C++26. If engine code needs C++26 features, use a newer Xcode runner (`macos-26`). |
| Linker `Undefined symbols ... _SDL_...` / `_FT_...` | A system framework is missing from `ios/project.yml` `dependencies`; add it. The full log is in `build-logs/xcodebuild-unsigned.log`. |
| `signing is half-configured` | Set both `IOS_SIGNING_CERTIFICATE_P12_BASE64` and `IOS_PROVISIONING_PROFILE_BASE64`. |
| `profile app id ... does not match bundle id` | Use a profile for `com.fanon.bvn.pocket` or set `IOS_BUNDLE_ID`. |
| `certificate is not included in the provisioning profile` | Regenerate the profile with that certificate. |
| Runner disk full | Standard macOS runners have little disk; use a `-large`/`-xlarge` runner. |
| Black screen / no touch on device | Collect `Console.app` logs; see BUILD_STATUS.md (runtime is untested). |
