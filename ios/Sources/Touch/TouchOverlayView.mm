
#import "TouchOverlayView.h"
#import "VirtualKeys.h"
#import "PocketVirtualInput.h"

#import <math.h>

extern NSNotificationName const BVNApplicationBecomesInactiveNotification;

#pragma mark - Control model

typedef NS_ENUM(NSInteger, BvnControl) {
    BvnControlNone = -1,
    BvnControlPadUp,
    BvnControlPadDown,
    BvnControlPadLeft,
    BvnControlPadRight,
    BvnControlAttack,
    BvnControlJump,
    BvnControlDash,
    BvnControlSkill,
    BvnControlUlt,
    BvnControlAssist,
    BvnControlEsc,
    BvnControlCount
};

typedef NS_ENUM(NSInteger, BvnTouchPhase) {
    BvnTouchPhaseBegan,
    BvnTouchPhaseMoved,
    BvnTouchPhaseEnded,
    BvnTouchPhaseCancelled
};

@interface BvnControlLayout : NSObject

@property (nonatomic, assign) BvnControl control;
@property (nonatomic, assign) int scancode;
@property (nonatomic, copy) NSString *label;
@property (nonatomic, copy) NSString *caption;
@property (nonatomic, assign) CGPoint center;
@property (nonatomic, assign) CGFloat radius;
@property (nonatomic, strong) CAShapeLayer *circle;
@property (nonatomic, strong) CALayer *container;
@property (nonatomic, strong) CATextLayer *labelLayer;
@property (nonatomic, strong) CATextLayer *captionLayer;

@end

@implementation BvnControlLayout
@end

#pragma mark - Helpers

static CGPathRef BvnCirclePath(CGRect rect) {
    return CGPathCreateWithEllipseInRect(rect, NULL);
}

static UIColor *BvnIdleFill(void) {
    return [UIColor colorWithWhite:0.12 alpha:0.42];
}

static UIColor *BvnPressedFill(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.30];
}

// Keep this mapping synchronized with PocketVirtualInput.h
// and the game's actions.json bindings.
static int BvnScancodeForControl(BvnControl control) {
    switch (control) {
        case BvnControlPadUp:    return POCKET_VIRTUAL_KEY_W;
        case BvnControlPadDown:  return POCKET_VIRTUAL_KEY_S;
        case BvnControlPadLeft:  return POCKET_VIRTUAL_KEY_A;
        case BvnControlPadRight: return POCKET_VIRTUAL_KEY_D;
        case BvnControlAttack:  return POCKET_VIRTUAL_KEY_J;
        case BvnControlJump:    return POCKET_VIRTUAL_KEY_K;
        case BvnControlDash:    return POCKET_VIRTUAL_KEY_L;
        case BvnControlSkill:   return POCKET_VIRTUAL_KEY_U;
        case BvnControlUlt:     return POCKET_VIRTUAL_KEY_I;
        case BvnControlAssist:  return POCKET_VIRTUAL_KEY_O;
        case BvnControlEsc:     return POCKET_VIRTUAL_KEY_ESCAPE;
        default:                return -1;
    }
}

static BOOL BvnValidControl(BvnControl control) {
    return control >= 0 && control < BvnControlCount;
}

#pragma mark - Overlay view

@interface TouchOverlayView () {
    // Number of active owners for every virtual control.
    // A key is released only when its last owner releases it.
    NSUInteger _controlHoldCount[BvnControlCount];

    // The D-pad has one dedicated finger. These flags prevent
    // repeated movement updates from incrementing the hold count.
    BOOL _padHeld[BvnControlCount];

    CGPoint _padCenter;
}

@property (nonatomic, strong) NSMapTable<UITouch *, NSNumber *> *touchControls;
@property (nonatomic, strong) NSMutableSet<UITouch *> *mouseTouches;
@property (nonatomic, strong) NSArray<BvnControlLayout *> *controls;

@property (nonatomic, assign) CGFloat mouseScale;

@property (nonatomic, weak) UITouch *padTouch;

@end

@implementation TouchOverlayView

static const CGFloat kSlop = 10.0;
static const CGFloat kPadRadius = 30.0;
static const CGFloat kPadOffset = 38.0;
static const CGFloat kPadDeadZone = 14.0;
static const CGFloat kPadCaptureSlop = 24.0;
static const CGFloat kPadSector = 0.38;

#pragma mark Initialization

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];

    if (self) {
        [self commonInit];
    }

    return self;
}

- (void)commonInit {
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = YES;

    _touchControls = [NSMapTable strongToStrongObjectsMapTable];
    _mouseTouches = [NSMutableSet set];

    for (NSInteger i = 0; i < BvnControlCount; ++i) {
        _controlHoldCount[i] = 0;
        _padHeld[i] = NO;
    }

    // SDL3 uses window points for mouse coordinates on iOS.
    // Default scale must therefore be 1.0.
    // An explicit override is available for custom engine configurations.
    _mouseScale = 1.0;

    NSString *overrideScale =
        NSProcessInfo.processInfo.environment[@"POCKET_TOUCH_MOUSE_SCALE"];

    if (overrideScale.length > 0) {
        CGFloat value = (CGFloat)overrideScale.doubleValue;

        if (isfinite(value) && value > 0.0) {
            _mouseScale = value;
        }
    }

    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(appBecameInactive)
                                                 name:BVNApplicationBecomesInactiveNotification
                                               object:nil];

    [self rebuildControls];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self releaseAllVirtualHeld];
}

- (void)appBecameInactive {
    [self releaseAllHeldInputs];
}

#pragma mark Layout

- (void)layoutSubviews {
    [super layoutSubviews];
    [self rebuildControls];
}

- (void)rebuildControls {
    for (CALayer *sub in self.layer.sublayers) {
        [sub removeFromSuperlayer];
    }

    NSMutableArray<BvnControlLayout *> *layouts =
        [NSMutableArray array];

    const CGSize b = self.bounds.size;
    const UIEdgeInsets safe = self.safeAreaInsets;

    if (b.width < 100 || b.height < 100) {
        _controls = layouts;
        return;
    }

    // --------------------------------------------------
    // D-pad
    // --------------------------------------------------

    const CGFloat padCX =
        safe.left + 18.0 + kPadOffset + kPadRadius;

    const CGFloat padCY =
        b.height - safe.bottom - 14.0 - kPadOffset - kPadRadius;

    _padCenter = CGPointMake(padCX, padCY);

    [layouts addObject:
        [self control:BvnControlPadUp
             scancode:POCKET_VIRTUAL_KEY_W
                label:@"\u25B2"
              caption:@""
              centerX:padCX
              centerY:padCY - kPadOffset
               radius:kPadRadius]];

    [layouts addObject:
        [self control:BvnControlPadDown
             scancode:POCKET_VIRTUAL_KEY_S
                label:@"\u25BC"
              caption:@""
              centerX:padCX
              centerY:padCY + kPadOffset
               radius:kPadRadius]];

    [layouts addObject:
        [self control:BvnControlPadLeft
             scancode:POCKET_VIRTUAL_KEY_A
                label:@"\u25C0"
              caption:@""
              centerX:padCX - kPadOffset
              centerY:padCY
               radius:kPadRadius]];

    [layouts addObject:
        [self control:BvnControlPadRight
             scancode:POCKET_VIRTUAL_KEY_D
                label:@"\u25B6"
              caption:@""
              centerX:padCX + kPadOffset
              centerY:padCY
               radius:kPadRadius]];

    // --------------------------------------------------
    // Action buttons
    // --------------------------------------------------

    const CGFloat right = b.width - safe.right;
    const CGFloat bottom = b.height - safe.bottom;

    [layouts addObject:
        [self control:BvnControlAttack
             scancode:POCKET_VIRTUAL_KEY_J
                label:@"J"
              caption:@"ATTACK"
              centerX:right - 86
              centerY:bottom - 92
               radius:42]];

    [layouts addObject:
        [self control:BvnControlJump
             scancode:POCKET_VIRTUAL_KEY_K
                label:@"K"
              caption:@"JUMP"
              centerX:right - 172
              centerY:bottom - 64
               radius:31]];

    [layouts addObject:
        [self control:BvnControlDash
             scancode:POCKET_VIRTUAL_KEY_L
                label:@"L"
              caption:@"DASH"
              centerX:right - 58
              centerY:bottom - 196
               radius:28]];

    [layouts addObject:
        [self control:BvnControlSkill
             scancode:POCKET_VIRTUAL_KEY_U
                label:@"U"
              caption:@"SKILL"
              centerX:right - 180
              centerY:bottom - 168
               radius:29]];

    [layouts addObject:
        [self control:BvnControlUlt
             scancode:POCKET_VIRTUAL_KEY_I
                label:@"I"
              caption:@"ULT"
              centerX:right - 100
              centerY:bottom - 274
               radius:26]];

    [layouts addObject:
        [self control:BvnControlAssist
             scancode:POCKET_VIRTUAL_KEY_O
                label:@"O"
              caption:@"ASST"
              centerX:right - 214
              centerY:bottom - 262
               radius:24]];

    // --------------------------------------------------
    // ESC
    // --------------------------------------------------

    [layouts addObject:
        [self control:BvnControlEsc
             scancode:POCKET_VIRTUAL_KEY_ESCAPE
                label:@"ESC"
              caption:@""
              centerX:b.width / 2
              centerY:safe.top + 22
               radius:18]];

    // Restore visual state after rotation/layout rebuild.
    for (BvnControlLayout *layout in layouts) {
        BOOL pressed =
            _controlHoldCount[layout.control] > 0;

        layout.circle.fillColor =
            pressed ? BvnPressedFill().CGColor
                    : BvnIdleFill().CGColor;

        layout.container.opacity = pressed ? 0.9 : 0.75;

        layout.container.transform =
            pressed
                ? CATransform3DMakeScale(0.92, 0.92, 1)
                : CATransform3DIdentity;
    }

    _controls = layouts;
}

- (BvnControlLayout *)control:(BvnControl)c
                     scancode:(int)scancode
                        label:(NSString *)label
                      caption:(NSString *)caption
                      centerX:(CGFloat)cx
                      centerY:(CGFloat)cy
                       radius:(CGFloat)r {

    BvnControlLayout *layout = [BvnControlLayout new];

    layout.control = c;
    layout.scancode = scancode;
    layout.label = label;
    layout.caption = caption;
    layout.center = CGPointMake(cx, cy);
    layout.radius = r;

    CALayer *container = [CALayer layer];

    container.frame =
        CGRectMake(cx - r - 4,
                   cy - r - 4,
                   (r + 4) * 2,
                   (r + 4) * 2);

    container.opacity = 0.75;

    [self.layer addSublayer:container];

    layout.container = container;

    CAShapeLayer *circle = [CAShapeLayer layer];

    const CGFloat d = (r + 4) * 2 - 8;

    circle.frame = CGRectMake(4, 4, d, d);

    CGPathRef path =
        BvnCirclePath(CGRectMake(0, 0, d, d));

    circle.path = path;
    CGPathRelease(path);

    circle.fillColor = BvnIdleFill().CGColor;
    circle.strokeColor =
        [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;

    circle.lineWidth = 1.5;

    [container addSublayer:circle];

    layout.circle = circle;

    CATextLayer *labelLayer = [CATextLayer layer];

    labelLayer.string = label;

    labelLayer.fontSize =
        (c == BvnControlEsc) ? 11 :
        (r >= 40 ? 22 : (r >= 28 ? 17 : 14));

    labelLayer.foregroundColor =
        [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;

    labelLayer.alignmentMode = kCAAlignmentCenter;

    const CGFloat lh = labelLayer.fontSize * 1.2;

    labelLayer.frame =
        CGRectMake(0,
                   caption.length > 0
                       ? container.frame.size.height / 2 - lh - 2
                       : container.frame.size.height / 2 - lh / 2,
                   container.frame.size.width,
                   lh);

    [container addSublayer:labelLayer];

    layout.labelLayer = labelLayer;

    if (caption.length > 0) {
        CATextLayer *captionLayer = [CATextLayer layer];

        captionLayer.string = caption;
        captionLayer.fontSize = 8;

        captionLayer.foregroundColor =
            [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;

        captionLayer.alignmentMode = kCAAlignmentCenter;

        captionLayer.frame =
            CGRectMake(0,
                       container.frame.size.height / 2 + 8,
                       container.frame.size.width,
                       10);

        [container addSublayer:captionLayer];

        layout.captionLayer = captionLayer;
    }

    return layout;
}

#pragma mark Hit testing

- (BvnControlLayout *)layoutAtPoint:(CGPoint)p {
    BvnControlLayout *best = nil;
    CGFloat bestDist = CGFLOAT_MAX;

    for (BvnControlLayout *layout in self.controls) {
        if (layout.control <= BvnControlPadRight) {
            continue;
        }

        const CGFloat dx = p.x - layout.center.x;
        const CGFloat dy = p.y - layout.center.y;

        const CGFloat dist = sqrt(dx * dx + dy * dy);

        if (dist <= layout.radius + kSlop &&
            dist < bestDist) {

            best = layout;
            bestDist = dist;
        }
    }

    return best;
}

- (BvnControlLayout *)layoutForControl:(BvnControl)c {
    for (BvnControlLayout *layout in self.controls) {
        if (layout.control == c) {
            return layout;
        }
    }

    return nil;
}

#pragma mark Visual state

- (void)setControlVisual:(BvnControl)c pressed:(BOOL)pressed {
    BvnControlLayout *layout = [self layoutForControl:c];

    if (!layout) {
        return;
    }

    layout.circle.fillColor =
        pressed ? BvnPressedFill().CGColor
                : BvnIdleFill().CGColor;

    layout.container.transform =
        pressed
            ? CATransform3DMakeScale(0.92, 0.92, 1)
            : CATransform3DIdentity;

    layout.container.opacity = pressed ? 0.9 : 0.75;
}

#pragma mark Reference-counted key state

// Acquire one ownership of a control.
// SDL KEY_DOWN is emitted only on the 0 -> 1 transition.
- (void)pressControl:(BvnControl)c {
    if (!BvnValidControl(c)) {
        return;
    }

    const NSUInteger previous = _controlHoldCount[c];

    _controlHoldCount[c] = previous + 1;

    if (previous == 0) {
        const int scancode = BvnScancodeForControl(c);

        if (scancode >= 0) {
            [VirtualKeys pressKey:scancode];
        }
    }

    [self setControlVisual:c pressed:YES];
}

// Release one ownership of a control.
// SDL KEY_UP is emitted only on the 1 -> 0 transition.
- (void)releaseControl:(BvnControl)c {
    if (!BvnValidControl(c)) {
        return;
    }

    if (_controlHoldCount[c] == 0) {
        return;
    }

    _controlHoldCount[c]--;

    if (_controlHoldCount[c] == 0) {
        const int scancode = BvnScancodeForControl(c);

        if (scancode >= 0) {
            [VirtualKeys releaseKey:scancode];
        }

        [self setControlVisual:c pressed:NO];
    } else {
        [self setControlVisual:c pressed:YES];
    }
}

- (void)releaseControlVisuals:(BvnControl)c {
    [self releaseControl:c];
}

#pragma mark Mouse ownership

- (void)beginMouseTouch:(UITouch *)touch atPoint:(CGPoint)p {
    if ([self.mouseTouches containsObject:touch]) {
        return;
    }

    const BOOL firstMouseTouch = self.mouseTouches.count == 0;

    [self.mouseTouches addObject:touch];

    // Set position before pressing the mouse button.
    [self sendMouse:p];

    if (firstMouseTouch) {
        [VirtualKeys mouseButton:1 pressed:YES];
    }
}

- (void)endMouseTouch:(UITouch *)touch {
    if (![self.mouseTouches containsObject:touch]) {
        return;
    }

    [self.mouseTouches removeObject:touch];

    // Release only when the final mouse finger lifts.
    if (self.mouseTouches.count == 0) {
        [VirtualKeys mouseButton:1 pressed:NO];
    }
}

#pragma mark Release all

- (void)releaseAllVirtualHeld {
    // Release every held virtual key.
    for (NSInteger i = 0; i < BvnControlCount; ++i) {
        if (_controlHoldCount[i] > 0) {
            const int scancode =
                BvnScancodeForControl((BvnControl)i);

            if (scancode >= 0) {
                [VirtualKeys releaseKey:scancode];
            }
        }

        _controlHoldCount[i] = 0;
        _padHeld[i] = NO;

        [self setControlVisual:(BvnControl)i pressed:NO];
    }

    // Release the mouse button once, regardless of finger count.
    if (self.mouseTouches.count > 0) {
        [VirtualKeys mouseButton:1 pressed:NO];
    }

    [self.mouseTouches removeAllObjects];
    [self.touchControls removeAllObjects];

    self.padTouch = nil;

    // Final safety net for any key state left in the C++ adapter.
    [VirtualKeys releaseAll];
}

- (void)releaseAllHeldInputs {
    [self releaseAllVirtualHeld];
}

#pragma mark D-pad

- (BOOL)padContainsPoint:(CGPoint)p {
    const CGFloat reach =
        kPadOffset + kPadRadius + kPadCaptureSlop;

    return hypot(p.x - _padCenter.x,
                 p.y - _padCenter.y) <= reach;
}

- (void)setPadControl:(BvnControl)c pressed:(BOOL)pressed {
    if (!BvnValidControl(c)) {
        return;
    }

    // Prevent repeated updates from acquiring the same key repeatedly.
    if (_padHeld[c] == pressed) {
        return;
    }

    _padHeld[c] = pressed;

    if (pressed) {
        [self pressControl:c];
    } else {
        [self releaseControl:c];
    }
}

- (void)updatePadForPoint:(CGPoint)p {
    const CGFloat dx = p.x - _padCenter.x;
    const CGFloat dy = p.y - _padCenter.y;

    const CGFloat len = hypot(dx, dy);

    BOOL left = NO;
    BOOL right = NO;
    BOOL up = NO;
    BOOL down = NO;

    if (len > kPadDeadZone) {
        const CGFloat t = len * kPadSector;

        left = dx < -t;
        right = dx > t;

        up = dy < -t;
        down = dy > t;
    }

    [self setPadControl:BvnControlPadLeft pressed:left];
    [self setPadControl:BvnControlPadRight pressed:right];
    [self setPadControl:BvnControlPadUp pressed:up];
    [self setPadControl:BvnControlPadDown pressed:down];
}

- (void)releasePad {
    [self setPadControl:BvnControlPadLeft pressed:NO];
    [self setPadControl:BvnControlPadRight pressed:NO];
    [self setPadControl:BvnControlPadUp pressed:NO];
    [self setPadControl:BvnControlPadDown pressed:NO];

    self.padTouch = nil;
}

#pragma mark Touch event entry points

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // The overlay intentionally owns the entire SDL window.
    return YES;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches
           withEvent:(UIEvent *)event {

    [self handleTouches:touches phase:BvnTouchPhaseBegan];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches
           withEvent:(UIEvent *)event {

    [self handleTouches:touches phase:BvnTouchPhaseMoved];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches
           withEvent:(UIEvent *)event {

    [self handleTouches:touches phase:BvnTouchPhaseEnded];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches
               withEvent:(UIEvent *)event {

    [self handleTouches:touches phase:BvnTouchPhaseCancelled];
}

#pragma mark Touch state machine

- (void)handleTouches:(NSSet<UITouch *> *)touches
                phase:(BvnTouchPhase)phase {

    const BOOL ended =
        (phase == BvnTouchPhaseEnded ||
         phase == BvnTouchPhaseCancelled);

    for (UITouch *touch in touches) {

        // --------------------------------------------------
        // Touch ended / cancelled
        // --------------------------------------------------

        if (ended) {

            if (touch == self.padTouch) {
                [self releasePad];
                continue;
            }

            NSNumber *controlNo =
                [self.touchControls objectForKey:touch];

            if (controlNo) {
                BvnControl control =
                    (BvnControl)controlNo.integerValue;

                [self releaseControlVisuals:control];

                [self.touchControls removeObjectForKey:touch];
            }

            [self endMouseTouch:touch];

            continue;
        }

        CGPoint p = [touch locationInView:self];

        // --------------------------------------------------
        // Dedicated D-pad finger
        // --------------------------------------------------

        if (touch == self.padTouch) {
            [self updatePadForPoint:p];
            continue;
        }

        if (self.padTouch == nil &&
            phase == BvnTouchPhaseBegan &&
            [self padContainsPoint:p]) {

            self.padTouch = touch;

            [self updatePadForPoint:p];

            continue;
        }

        NSNumber *previous =
            [self.touchControls objectForKey:touch];

        BvnControl previousControl =
            previous
                ? (BvnControl)previous.integerValue
                : BvnControlNone;

        // Do not interpret a second finger inside the D-pad
        // region as a world-map mouse click.
        if ([self padContainsPoint:p]) {

            if (previousControl != BvnControlNone) {
                [self releaseControlVisuals:previousControl];

                [self.touchControls removeObjectForKey:touch];
            }

            [self endMouseTouch:touch];

            continue;
        }

        // --------------------------------------------------
        // Action buttons
        // --------------------------------------------------

        BvnControlLayout *hit = [self layoutAtPoint:p];

        if (hit) {

            // If this finger was controlling the mouse,
            // release its mouse ownership first.
            [self endMouseTouch:touch];

            // Transfer ownership only when the finger
            // actually changes to another control.
            if (previousControl != hit.control) {

                if (previousControl != BvnControlNone) {
                    [self releaseControlVisuals:previousControl];
                }

                [self pressControl:hit.control];
            }

            [self.touchControls setObject:@(hit.control)
                                   forKey:touch];

            continue;
        }

        // --------------------------------------------------
        // Mouse-driven screens / MUSOU world map
        // --------------------------------------------------

        if (previousControl != BvnControlNone) {

            [self releaseControlVisuals:previousControl];

            [self.touchControls removeObjectForKey:touch];
        }

        if ([self.mouseTouches containsObject:touch]) {

            if (phase == BvnTouchPhaseMoved) {
                [self sendMouse:p];
            }

        } else {

            [self beginMouseTouch:touch atPoint:p];
        }
    }
}

#pragma mark Mouse coordinates

- (void)sendMouse:(CGPoint)p {
    // SDL3 iOS mouse events use window coordinates (points).
    // Do not multiply by Retina/contentScaleFactor.
    const CGFloat scale = self.mouseScale;

    [VirtualKeys mouseMoveX:p.x * scale
                          y:p.y * scale];
}

@end
