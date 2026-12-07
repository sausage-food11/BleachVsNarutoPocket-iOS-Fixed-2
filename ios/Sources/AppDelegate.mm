#import "AppDelegate.h"
#import "GameViewController.h"

// Posted to the touch overlay when the app is about to leave the foreground,
// so every held virtual key is released and nothing gets stuck.
NSNotificationName const BVNApplicationBecomesInactiveNotification = @"BVNApplicationBecomesInactive";

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
    didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:UIScreen.mainScreen.bounds];
    self.window.rootViewController = [[GameViewController alloc] init];
    [self.window makeKeyAndVisible];

    // Landscape-only, fullscreen, no status bar (Info.plist declares the same;
    // these enforce it at runtime). The notch/safe areas are handled by the
    // touch overlay's safeAreaInsets layout, so nothing is cropped or hidden.
    application.idleTimerDisabled = YES;

    __weak typeof(self) weakSelf = self;
    [[NSNotificationCenter defaultCenter]
        addObserverForName:UIApplicationWillResignActiveNotification
                    object:application
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(NSNotification *note) {
        [weakSelf syncOrientation];
        [[NSNotificationCenter defaultCenter]
            postNotificationName:BVNApplicationBecomesInactiveNotification object:nil];
    }];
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

// Keep the interface landscape (both landscape orientations are supported;
// portrait is never offered on iPhone).
- (void)syncOrientation {
    UIInterfaceOrientation orientation = UIInterfaceOrientationUnknown;
    if (@available(iOS 16.0, *)) {
        // effectiveGeometry is iOS 16+; the app still deploys to iOS 15.
        orientation = self.window.windowScene.effectiveGeometry.interfaceOrientation;
    } else {
        orientation = self.window.windowScene.interfaceOrientation;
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

// iOS may suspend the app in the background; tell the touch overlay to release
// all held inputs so nothing is stuck when the app returns. Saves are written
// through POCKET_SAVE_ROOT on every change, so no flushing is needed here.
- (void)applicationDidEnterBackground:(UIApplication *)application {
    [[NSNotificationCenter defaultCenter]
        postNotificationName:BVNApplicationBecomesInactiveNotification object:nil];
}

@end