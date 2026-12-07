#import "GameViewController.h"
#import "Touch/TouchOverlayView.h"
#import "Touch/PocketVirtualInput.h"

#import <unistd.h>
#import <string>
#import <vector>

@interface GameViewController ()
@property (nonatomic, strong) TouchOverlayView *overlay;
@property (nonatomic, strong) NSTimer *placementTimer;
@end

@implementation GameViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;

    _overlay = [[TouchOverlayView alloc] initWithFrame:self.view.bounds];
    _overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

    [self startEngine];
    [self startOverlayPlacement];
}

// SDL3's UIKit backend creates its OWN UIWindow (SDL_uikitwindow.m:
// [[UIWindow alloc] initWithWindowScene:]), as a sibling of this app's host
// window, and it sets UIApplication.statusBarHidden = NO unless the window
// carries the FULLSCREEN/BORDERLESS flag (the engine's window does not).
// So: poll until that SDL window exists, then (1) move the touch overlay into
// it on top, (2) restore the hidden status bar, and (3) hide our host window
// so only the game + overlay are live.
- (void)startOverlayPlacement {
    __weak typeof(self) weakSelf = self;
    self.placementTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) { [timer invalidate]; return; }

        UIWindow *sdlWindow = nil;
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:[UIWindowScene class]]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows) {
                NSString *rcClass = NSStringFromClass([w.rootViewController class]);
                NSString *viewClass = NSStringFromClass([w.rootViewController.view class]);
                if ([rcClass containsString:@"SDL"] || [viewClass containsString:@"SDL"]) {
                    sdlWindow = w;
                    break;
                }
            }
            if (sdlWindow) break;
        }
        if (!sdlWindow) return;

        // The engine forced the status bar visible at window creation; the
        // app is fullscreen landscape with no status bar (Info.plist).
        UIApplication.sharedApplication.statusBarHidden = YES;

        if (self.overlay.superview != sdlWindow) {
            self.overlay.frame = sdlWindow.bounds;
            self.overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [sdlWindow addSubview:self.overlay];
        }
        [sdlWindow bringSubviewToFront:self.overlay];

        // Only the game window + overlay stay live.
        self.view.window.hidden = YES;

        [timer invalidate];
        self.placementTimer = nil;
    }];
}

- (void)startEngine {
    // Resources are embedded in the IPA: the converted game project ships at
    // <bundle>/Resources/project and the engine's system files at
    // <bundle>/Resources/.engine (staged by scripts/ios/build_app.sh).
    // Pocket2D resolves ".engine" relative to the working directory, so run
    // the loop with the Resources folder as cwd.
    NSString *resourcePath = [[NSBundle mainBundle] resourcePath];
    if (chdir(resourcePath.UTF8String) != 0) {
        NSLog(@"BleachVsNarutoPocket: chdir(%@) failed", resourcePath);
    }

    // Saves and mutable data live in Documents (Application Support class),
    // never in the read-only bundle.
    NSArray<NSString *> *docs =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *saveRoot = docs.count > 0 ? [docs[0] stringByAppendingPathComponent:@"BleachVsNarutoPocket"]
                                        : NSTemporaryDirectory();

    NSString *project = [resourcePath stringByAppendingPathComponent:@"project"];
    std::vector<std::string> args;
    args.push_back("game");
    args.push_back("--project");
    args.push_back(project.UTF8String);
    args.push_back("--save-dir");
    args.push_back(saveRoot.UTF8String);

    // The engine runs on the MAIN thread: SDL3's UIKit backend creates its
    // window on the calling thread, and the engine's SDL_PollEvent spins the
    // main run loop (UIKit_PumpEvents -> CFRunLoopRunInMode), so the touch
    // overlay, this placement timer and app notifications keep being
    // delivered while the game loop runs — the standard SDL-on-iOS pattern.
    dispatch_async(dispatch_get_main_queue(), ^{
        std::vector<char *> argv;
        argv.reserve(args.size());
        for (auto &a : args) argv.push_back(const_cast<char *>(a.c_str()));
        int status = PocketRunGame((int)argv.size(), argv.data());
        NSLog(@"BleachVsNarutoPocket: engine exited with %d", status);
    });
}

- (void)viewWillTransitionToSize:(CGSize)size
       withTransitionCoordinator:(id<UIViewControllerTransitionCoordinator>)coordinator {
    [super viewWillTransitionToSize:size withTransitionCoordinator:coordinator];
    // Inputs held across a rotation must not stick.
    [self.overlay releaseAllHeldInputs];
}

@end
