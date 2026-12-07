#import <Foundation/Foundation.h>

// Thin Objective-C++ wrapper over the Pocket2D C input adapter ABI
// (PocketVirtualInput.h). All calls are thread-safe: they synthesize SDL
// events on SDL's queue, which the engine polls on its own loop thread.
NS_ASSUME_NONNULL_BEGIN

@interface VirtualKeys : NSObject

// key = PocketVirtualKey enum value (SDL scancode)
+ (void)pressKey:(int)key;
+ (void)releaseKey:(int)key;
+ (void)releaseAll;

// window-pixel coordinates for the MUSOU world map / mouse screens
+ (void)mouseMoveX:(double)x y:(double)y;
+ (void)mouseButton:(int)button pressed:(BOOL)pressed;

@end

NS_ASSUME_NONNULL_END
