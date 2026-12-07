#ifndef POCKET_VIRTUAL_INPUT_H
#define POCKET_VIRTUAL_INPUT_H

/*
 * C ABI the iOS app (Objective-C++ touch controller) calls to feed virtual
 * input into Pocket2D. The touch overlay synthesizes exactly the same SDL key
 * and mouse events a desktop keyboard/mouse would produce, so the original
 * gameplay (Lua BVNInput predicates, combos, menus) is untouched: the events
 * enter the engine through its normal SDL event queue.
 *
 * Keep this file in sync with the copy under the iOS app's Sources/Touch/.
 */
#ifdef __cplusplus
extern "C" {
#endif

/* SDL3 scancodes (SDL_Scancode) of the BleachVsNarutoPocket player 1 keys,
 * matching the game's actions.json bindings (A/D/W/S move+guard, J attack,
 * K jump, L dash, U skill, I ultimate, O assist/burst) plus menu keys. */
enum PocketVirtualKey {
    POCKET_VIRTUAL_KEY_A = 4,
    POCKET_VIRTUAL_KEY_D = 7,
    POCKET_VIRTUAL_KEY_W = 26,
    POCKET_VIRTUAL_KEY_S = 22,
    POCKET_VIRTUAL_KEY_J = 13,
    POCKET_VIRTUAL_KEY_K = 14,
    POCKET_VIRTUAL_KEY_L = 15,
    POCKET_VIRTUAL_KEY_U = 24,
    POCKET_VIRTUAL_KEY_I = 12,
    POCKET_VIRTUAL_KEY_O = 18,
    POCKET_VIRTUAL_KEY_ESCAPE = 41,
    POCKET_VIRTUAL_KEY_RETURN = 40,
    POCKET_VIRTUAL_KEY_BACKSPACE = 42,
    POCKET_VIRTUAL_KEY_SPACE = 44
};

/* Blocking: boots Pocket2D and runs the game loop until the game quits.
 * The iOS app calls this ON THE MAIN THREAD (SDL3's UIKit backend creates
 * its window/view on the calling thread, and UIKit_PumpEvents - invoked by
 * the engine's SDL_PollEvent - spins the main run loop, so UIKit touches,
 * timers and notifications keep being delivered while the loop runs; this
 * is the standard SDL-on-iOS integration). argv[0] is the program name;
 * pass "--project <path>" and "--save-dir <path>". */
int PocketRunGame(int argc, char **argv);

/* Virtual keyboard: press/release one scancode (repeat-safe; pressing an
 * already held key is ignored, releasing an unheld key is ignored). */
void PocketInputPressKey(int scancode);
void PocketInputReleaseKey(int scancode);

/* Virtual mouse for the MUSOU world map and mouse-driven screens:
 * window-pixel coordinates, left/right buttons (1/3). */
void PocketInputMouseMove(double x, double y);
void PocketInputMouseButton(int button, int pressed);

/* Release every virtual key currently held by the touch controller (app
 * backgrounding, touch cancellation, control hand-off). Never leaves input
 * stuck after the finger leaves the screen. */
void PocketInputReleaseAll(void);

#ifdef __cplusplus
}
#endif

#endif /* POCKET_VIRTUAL_INPUT_H */
