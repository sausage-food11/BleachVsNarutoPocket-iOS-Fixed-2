# Installing the IPA on an iPhone XS Max (no jailbreak, no personal Mac)

The GitHub Actions workflow uploads **`BleachVsNarutoPocket.ipa`** as the
artifact `BleachVsNarutoPocket-iOS-IPA`. Download it from the run's
*Artifacts* section.

## Case A — workflow signed the IPA for you

If the repository has these **Secrets** set, the IPA is already signed:

| Secret | Content |
| --- | --- |
| `IOS_SIGNING_CERTIFICATE_P12_BASE64` | base64 of the .p12 (cert + private key) |
| `IOS_SIGNING_CERTIFICATE_PASSWORD` | p12 password |
| `IOS_PROVISIONING_PROFILE_BASE64` | base64 of the .mobileprovision |
| optional `IOS_SIGNING_IDENTITY` | auto-detected from the .p12 when absent |
| optional `IOS_BUNDLE_ID` | only if your profile's app id differs from `com.fanon.bvn.pocket` |

All of P12 + profile are required together; one without the other fails the build instead of silently producing an unsigned IPA.

Nothing private is ever hardcoded in the repository. Install with:

- **Apple Configurator** (any Mac), or
- **Sideloadly / AltStore / SidePilot** with your Apple ID, or
- `ios-deploy` / `cfgutil`.

With a free Apple ID the profile expires after 7 days — re-run the workflow
with a new profile, or use Case B.

## Case B — unsigned IPA (default)

An unsigned IPA cannot be installed directly; re-sign it once on any machine:

1. **Sideloadly** (Windows/macOS, free): drag the IPA in, sign in with an
   Apple ID, install to the connected iPhone XS Max. Simplest path.
2. **AltStore + AltServer**: same idea, self-refreshing.
3. **Xcode** (if you ever have a Mac): add the IPA's Payload app to a project
   with your team, or use `xcrun devicectl device install app`.

After installing: trust the developer profile once under
*Settings → General → VPN & Device Management*.

## On the phone

- Launch **死神VS火影 Pocket**. Everything is embedded: no internet needed
  (test with airplane mode).
- Controls: D-pad left (A/D/W/S — S is guard/down modifier), right cluster
  **J attack, K jump, L dash, U skill, I ultimate, O assist/burst**, ESC top
  center (back/pause). Combos are the originals: S+J, W+J, U/S+U/W+U,
  I/W+I/S+I, J+K transformation, direction+J/U throws.
- Saves live in the app's Documents folder and survive updates.
- NET PLAY rooms with typed room codes are impractical on touch; LAN/code
  host-join and all offline modes work with the touch controls.

## If something is off on device

- MUSOU map cursor misplaced → set `POCKET_TOUCH_MOUSE_SCALE` (or rebuild
  with the corrected factor in `TouchOverlayView.mm`).
- FPS below target → record frame times with the engine FPS overlay
  (`show_fps` in `game.config`) in menu / 1v1 / heavy effects / Team Battle
  and report the numbers; do not assume 60 FPS without measurement.