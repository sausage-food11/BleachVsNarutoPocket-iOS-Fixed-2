#import <UIKit/UIKit.h>
#import "AppDelegate.h"

// UIApplicationMain runs the UIKit run loop; Pocket2D's SDL3 UIKit backend
// creates its own window; GameViewController runs the engine loop on the MAIN
// thread (dispatch_async on the main queue), and SDL's event pump spins the
// main run loop so UIKit touches, timers and notifications keep being served.
int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
    }
}
