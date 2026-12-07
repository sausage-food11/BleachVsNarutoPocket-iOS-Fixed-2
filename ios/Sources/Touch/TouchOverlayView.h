#import <UIKit/UIKit.h>

// On-screen touch controls over the running game (landscape iPhone).
//
// Layout (player 1 mapping, exactly the game's actions.json bindings):
//   left:  D-pad  ▲▼◀▶  -> W / S / A / D  (move, up/down modifier, guard)
//   right: ATTACK (J), JUMP (K), DASH (L), SKILL (U), ULT (I), ASSIST (O)
//   top:   ESC (back / pause)
// Touches outside the controls act as a mouse (MUSOU world map, mouse menus).
//
// Multi-touch: every finger has its own state; sliding across D-pad cells
// presses/releases as the finger crosses; buttons support hold and
// press-while-another-is-held, so S+J, W+J, guard+jump, J+K wankai, direction
// throws and every combo from the original kernel keep working through the
// exact same input events a keyboard produces.
@interface TouchOverlayView : UIView

// Release every held virtual key (app backgrounding, rotation, teardown).
- (void)releaseAllHeldInputs;

@end
