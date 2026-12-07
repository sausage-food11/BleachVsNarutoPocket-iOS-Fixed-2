#import "VirtualKeys.h"
#import "PocketVirtualInput.h"

@implementation VirtualKeys

+ (void)pressKey:(int)key { PocketInputPressKey(key); }
+ (void)releaseKey:(int)key { PocketInputReleaseKey(key); }
+ (void)releaseAll { PocketInputReleaseAll(); }

+ (void)mouseMoveX:(double)x y:(double)y { PocketInputMouseMove(x, y); }
+ (void)mouseButton:(int)button pressed:(BOOL)pressed {
    PocketInputMouseButton(button, pressed ? 1 : 0);
}

@end
