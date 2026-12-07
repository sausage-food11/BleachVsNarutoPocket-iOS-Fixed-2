
#import "AppDelegate.h"
#import "GameViewController.h"

// External linkage is required because TouchOverlayView.mm references
// this notification from another translation unit.
extern NSNotificationName const BVNApplicationBecomesInactiveNotification =
    @"BVNApplicationBecomesInactive";

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {

    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[GameViewController alloc] init];
    [self.window makeKeyAndVisible];

    // Keep the display awake while playing.
    application.idleTimerDisabled = YES;

    __weak typeof(self) weakSelf = self;

    // Release virtual inputs whenever the application becomes inactive.
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationWillResignActiveNotification
                    object:application
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {

        [weakSelf syncOrientation];

        [[NSNotificationCenter defaultCenter]
            postNotificationName:BVNApplicationBecomesInactiveNotification
                          object:nil];
    }];

    // Restore orientation synchronization when the app becomes active.
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:application
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {

        [weakSelf syncOrientation];
    }];

    [self syncOrientation];

    return YES;
}

// Keep the interface in landscape orientation.
- (void)syncOrientation {

    UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;

    if (@available(iOS 16.0, *)) {
        orientation =
            self.window.windowScene.effectiveGeometry.interfaceOrientation;
    } else {
        orientation =
            self.window.windowScene.interfaceOrientation;
    }

    if (orientation == UIInterfaceOrientationPortrait ||
        orientation == UIInterfaceOrientationPortraitUpsideDown ||
        orientation == UIInterfaceOrientationUnknown) {

        [UIViewController attemptRotationToDeviceOrientation];
    }
}

- (UIInterfaceOrientationMask)application:(UIApplication *)application
    supportedInterfaceOrientationsForWindow:(UIWindow *)window {

    return UIInterfaceOrientationMaskLandscape;
}

// Release all held virtual inputs before the application enters background.
- (void)applicationDidEnterBackground:(UIApplication *)application {

    [[NSNotificationCenter defaultCenter]
        postNotificationName:BVNApplicationBecomesInactiveNotification
                      object:nil];
}

@end
