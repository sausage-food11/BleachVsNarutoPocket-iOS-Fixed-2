# Virtual control → engine input mapping

Source of truth: `actions.json` (player 1) and `ios/Sources/Touch/PocketVirtualInput.h`.
The overlay injects ordinary SDL key events (`SDL_PushEvent`), so the Lua `BVNInput` logic is untouched.

| Virtual control | SDL key | actions.json action | Notes |
| --- | --- | --- | --- |
| D-pad left / right | A / D | `p1_move` (axis) | one finger, 8-way |
| D-pad up | W | `p1_up` | |
| D-pad down | S | `p1_down` | also guard |
| ATTACK | J | `p1_attack` | |
| JUMP | K | `p1_jump` | |
| DASH | L | `p1_dash` | |
| SKILL | U | `p1_skill` | |
| ULT | I | `p1_super` | |
| ASSIST | O | `p1_assist` | burst / next team member in MUSOU |
| ESC | Escape | `back` | pause/back |
| Touch outside controls | mouse button 1 + motion | – | MUSOU map / mouse menus |

Behaviour (code in `TouchOverlayView.mm`):
- Each finger is tracked independently (`multipleTouchEnabled`). The D-pad finger owns the pad until it lifts; button fingers can slide between buttons.
- Diagonals: the finger's offset from the pad centre presses up to two of W/A/S/D (sector 0.38·|v|, dead zone 14 pt). The original code picked one cell only, so single-finger diagonals were impossible.
- Release: touch end/cancel, app resign-active, background and rotation call `releaseAllHeldInputs` → `PocketInputReleaseAll`.
