#import "TouchOverlayView.h"
#import "VirtualKeys.h"
#import "PocketVirtualInput.h"

// Posted by AppDelegate when the app is about to leave the foreground.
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

// Declared before first use (the original file declared it after the touches*
// methods that use it, which does not compile).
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

static UIColor *BvnIdleFill(void) { return [UIColor colorWithWhite:0.12 alpha:0.42]; }
static UIColor *BvnPressedFill(void) { return [UIColor colorWithWhite:1.0 alpha:0.30]; }

#pragma mark - Overlay view

@interface TouchOverlayView () {
    // Per-control held state (one entry per control, independent of fingers).
    BvnControl _held[BvnControlCount];
    // D-pad centre (view coordinates), recomputed by rebuildControls.
    CGPoint _padCenter;
}
// Current control per touch, plus which touches act as mouse pointers.
@property (nonatomic, strong) NSMapTable<UITouch *, NSNumber *> *touchControls;
@property (nonatomic, strong) NSMutableSet<UITouch *> *mouseTouches;
@property (nonatomic, strong) NSArray<BvnControlLayout *> *controls;
@property (nonatomic, assign) CGFloat mouseScale;
// The single finger currently steering the D-pad (8-way, diagonals supported).
@property (nonatomic, weak) UITouch *padTouch;
@end

@implementation TouchOverlayView

static const CGFloat kSlop = 10.0;      // extra hit tolerance around circles
static const CGFloat kPadRadius = 30.0;
static const CGFloat kPadOffset = 38.0;
static const CGFloat kPadDeadZone = 14.0;   // no direction inside this radius
static const CGFloat kPadCaptureSlop = 24.0; // extra reach around the cross to start steering
static const CGFloat kPadSector = 0.38;     // |axis| > 0.38*|v| presses that axis (~22.5 deg sectors)

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) [self commonInit];
    return self;
}

- (void)commonInit {
    self.backgroundColor = UIColor.clearColor;
    self.multipleTouchEnabled = YES;
    _touchControls = [NSMapTable strongToStrongObjectsMapTable];
    _mouseTouches = [NSMutableSet set];
    for (int i = 0; i < BvnControlCount; ++i) _held[i] = BvnControlNone;

    // Mouse coordinate scale: UIKit points -> SDL window pixels. SDL on iOS
    // runs its window in physical pixels; POCKET_TOUCH_MOUSE_SCALE overrides
    // the mapping if a device needs different coordinates (verified on device).
    NSString *overrideScale = NSProcessInfo.processInfo.environment[@"POCKET_TOUCH_MOUSE_SCALE"];
    _mouseScale = overrideScale.length > 0 ? overrideScale.doubleValue : 0.0;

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

// Rebuild control geometry for the current bounds + safe area (notch).
- (void)rebuildControls {
    for (CALayer *sub in self.layer.sublayers) [sub removeFromSuperlayer];
    NSMutableArray<BvnControlLayout *> *layouts = [NSMutableArray array];

    const CGSize b = self.bounds.size;
    const UIEdgeInsets safe = self.safeAreaInsets;
    if (b.width < 100 || b.height < 100) { _controls = layouts; return; }

    // --- D-pad (left thumb): 4 circles in a cross; sliding across cells ---
    const CGFloat padCX = safe.left + 18.0 + kPadOffset + kPadRadius;
    const CGFloat padCY = b.height - safe.bottom - 14.0 - kPadOffset - kPadRadius;
    _padCenter = CGPointMake(padCX, padCY);
    [layouts addObject:[self control:BvnControlPadUp    scancode:POCKET_VIRTUAL_KEY_W label:@"\u25B2" caption:@"" centerX:padCX            centerY:padCY - kPadOffset radius:kPadRadius]];
    [layouts addObject:[self control:BvnControlPadDown  scancode:POCKET_VIRTUAL_KEY_S label:@"\u25BC" caption:@"" centerX:padCX            centerY:padCY + kPadOffset radius:kPadRadius]];
    [layouts addObject:[self control:BvnControlPadLeft  scancode:POCKET_VIRTUAL_KEY_A label:@"\u25C0" caption:@"" centerX:padCX - kPadOffset centerY:padCY           radius:kPadRadius]];
    [layouts addObject:[self control:BvnControlPadRight scancode:POCKET_VIRTUAL_KEY_D label:@"\u25B6" caption:@"" centerX:padCX + kPadOffset centerY:padCY           radius:kPadRadius]];

    // --- Action buttons (right thumb), sized for thumb reach in landscape ---
    const CGFloat right = b.width - safe.right;
    const CGFloat bottom = b.height - safe.bottom;
    [layouts addObject:[self control:BvnControlAttack scancode:POCKET_VIRTUAL_KEY_J label:@"J" caption:@"ATTACK" centerX:right - 86  centerY:bottom - 92  radius:42]];
    [layouts addObject:[self control:BvnControlJump   scancode:POCKET_VIRTUAL_KEY_K label:@"K" caption:@"JUMP"   centerX:right - 172 centerY:bottom - 64  radius:31]];
    [layouts addObject:[self control:BvnControlDash   scancode:POCKET_VIRTUAL_KEY_L label:@"L" caption:@"DASH"   centerX:right - 58  centerY:bottom - 196 radius:28]];
    [layouts addObject:[self control:BvnControlSkill  scancode:POCKET_VIRTUAL_KEY_U label:@"U" caption:@"SKILL"  centerX:right - 180 centerY:bottom - 168 radius:29]];
    [layouts addObject:[self control:BvnControlUlt    scancode:POCKET_VIRTUAL_KEY_I label:@"I" caption:@"ULT"    centerX:right - 100 centerY:bottom - 274 radius:26]];
    [layouts addObject:[self control:BvnControlAssist scancode:POCKET_VIRTUAL_KEY_O label:@"O" caption:@"ASST"   centerX:right - 214 centerY:bottom - 262 radius:24]];

    // --- ESC (back / pause), top center, away from the notch edge ---
    [layouts addObject:[self control:BvnControlEsc scancode:POCKET_VIRTUAL_KEY_ESCAPE label:@"ESC" caption:@"" centerX:b.width / 2 centerY:safe.top + 22 radius:18]];

    // Restore any held controls after a rebuild (e.g. rotation).
    for (BvnControlLayout *layout in layouts) {
        if (_held[layout.control] == layout.control) {
            layout.circle.fillColor = BvnPressedFill().CGColor;
            layout.container.opacity = 0.9;
        } else {
            layout.container.opacity = 0.75;
        }
    }
    _controls = layouts;
}

- (BvnControlLayout *)control:(BvnControl)c scancode:(int)scancode label:(NSString *)label
                      caption:(NSString *)caption centerX:(CGFloat)cx centerY:(CGFloat)cy radius:(CGFloat)r {
    BvnControlLayout *layout = [BvnControlLayout new];
    layout.control = c;
    layout.scancode = scancode;
    layout.label = label;
    layout.caption = caption;
    layout.center = CGPointMake(cx, cy);
    layout.radius = r;

    CALayer *container = [CALayer layer];
    container.frame = CGRectMake(cx - r - 4, cy - r - 4, (r + 4) * 2, (r + 4) * 2);
    container.opacity = 0.75;
    [self.layer addSublayer:container];
    layout.container = container;

    CAShapeLayer *circle = [CAShapeLayer layer];
    const CGFloat d = (r + 4) * 2 - 8;
    circle.frame = CGRectMake(4, 4, d, d);
    CGPathRef path = BvnCirclePath(CGRectMake(0, 0, d, d));
    circle.path = path;
    CGPathRelease(path);
    circle.fillColor = BvnIdleFill().CGColor;
    circle.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
    circle.lineWidth = 1.5;
    [container addSublayer:circle];
    layout.circle = circle;

    CATextLayer *labelLayer = [CATextLayer layer];
    labelLayer.string = label;
    labelLayer.fontSize = (c == BvnControlEsc) ? 11 : (r >= 40 ? 22 : (r >= 28 ? 17 : 14));
    labelLayer.foregroundColor = [UIColor colorWithWhite:1.0 alpha:0.9].CGColor;
    labelLayer.alignmentMode = kCAAlignmentCenter;
    const CGFloat lh = labelLayer.fontSize * 1.2;
    labelLayer.frame = CGRectMake(0,
                                  caption.length > 0 ? container.frame.size.height / 2 - lh - 2
                                                     : container.frame.size.height / 2 - lh / 2,
                                  container.frame.size.width, lh);
    [container addSublayer:labelLayer];
    layout.labelLayer = labelLayer;

    if (caption.length > 0) {
        CATextLayer *captionLayer = [CATextLayer layer];
        captionLayer.string = caption;
        captionLayer.fontSize = 8;
        captionLayer.foregroundColor = [UIColor colorWithWhite:1.0 alpha:0.55].CGColor;
        captionLayer.alignmentMode = kCAAlignmentCenter;
        captionLayer.frame = CGRectMake(0, container.frame.size.height / 2 + 8, container.frame.size.width, 10);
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
        if (layout.control <= BvnControlPadRight) continue; // D-pad is handled as one 8-way region
        const CGFloat dx = p.x - layout.center.x;
        const CGFloat dy = p.y - layout.center.y;
        const CGFloat dist = sqrt(dx * dx + dy * dy);
        if (dist <= layout.radius + kSlop && dist < bestDist) {
            best = layout;
            bestDist = dist;
        }
    }
    return best;
}

- (BvnControlLayout *)layoutForControl:(BvnControl)c {
    for (BvnControlLayout *layout in self.controls) {
        if (layout.control == c) return layout;
    }
    return nil;
}

#pragma mark Input state

- (void)setControlPressed:(BOOL)pressed forLayout:(BvnControlLayout *)layout {
    if (pressed) {
        if (_held[layout.control] == BvnControlNone) {
            _held[layout.control] = layout.control;
            [VirtualKeys pressKey:layout.scancode];
        }
        layout.circle.fillColor = BvnPressedFill().CGColor;
        layout.container.transform = CATransform3DMakeScale(0.92, 0.92, 1);
        layout.container.opacity = 0.9;
    } else {
        if (_held[layout.control] == layout.control) {
            _held[layout.control] = BvnControlNone;
            [VirtualKeys releaseKey:layout.scancode];
        }
        layout.circle.fillColor = BvnIdleFill().CGColor;
        layout.container.transform = CATransform3DIdentity;
        layout.container.opacity = 0.75;
    }
}

- (void)releaseControlVisuals:(BvnControl)c {
    BvnControlLayout *layout = [self layoutForControl:c];
    if (layout) [self setControlPressed:NO forLayout:layout];
}

- (void)releaseAllVirtualHeld {
    for (int i = 0; i < BvnControlCount; ++i) {
        if (_held[i] != BvnControlNone) [self releaseControlVisuals:i];
    }
    if (self.mouseTouches.count > 0) [VirtualKeys mouseButton:1 pressed:NO];
    [self.mouseTouches removeAllObjects];
    [self.touchControls removeAllObjects];
    self.padTouch = nil;
    [VirtualKeys releaseAll];
}

- (void)releaseAllHeldInputs {
    [self releaseAllVirtualHeld];
}

#pragma mark D-pad (8-way)

- (BOOL)padContainsPoint:(CGPoint)p {
    const CGFloat reach = kPadOffset + kPadRadius + kPadCaptureSlop;
    return hypot(p.x - _padCenter.x, p.y - _padCenter.y) <= reach;
}

// One finger can hold two adjacent cells (e.g. up+right = diagonal): the
// finger's offset from the pad centre decides which of W/A/S/D are down.
- (void)updatePadForPoint:(CGPoint)p {
    const CGFloat dx = p.x - _padCenter.x;
    const CGFloat dy = p.y - _padCenter.y;
    const CGFloat len = hypot(dx, dy);
    BOOL left = NO, right = NO, up = NO, down = NO;
    if (len > kPadDeadZone) {
        const CGFloat t = len * kPadSector;
        left = dx < -t; right = dx > t; up = dy < -t; down = dy > t;
    }
    [self setPadControl:BvnControlPadLeft pressed:left];
    [self setPadControl:BvnControlPadRight pressed:right];
    [self setPadControl:BvnControlPadUp pressed:up];
    [self setPadControl:BvnControlPadDown pressed:down];
}

- (void)setPadControl:(BvnControl)c pressed:(BOOL)pressed {
    BvnControlLayout *layout = [self layoutForControl:c];
    if (layout) [self setControlPressed:pressed forLayout:layout];
}

- (void)releasePad {
    [self setPadControl:BvnControlPadLeft pressed:NO];
    [self setPadControl:BvnControlPadRight pressed:NO];
    [self setPadControl:BvnControlPadUp pressed:NO];
    [self setPadControl:BvnControlPadDown pressed:NO];
    self.padTouch = nil;
}

#pragma mark Touches

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event { return YES; }

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self handleTouches:touches phase:BvnTouchPhaseBegan];
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self handleTouches:touches phase:BvnTouchPhaseMoved];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self handleTouches:touches phase:BvnTouchPhaseEnded];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    // System gestures, calls, control-center slides: release everything this
    // view held so no input sticks.
    [self handleTouches:touches phase:BvnTouchPhaseCancelled];
}

- (void)handleTouches:(NSSet<UITouch *> *)touches phase:(BvnTouchPhase)phase {
    const BOOL ended = (phase == BvnTouchPhaseEnded || phase == BvnTouchPhaseCancelled);
    for (UITouch *touch in touches) {
        if (ended) {
            if (touch == self.padTouch) {
                [self releasePad];
                continue;
            }
            NSNumber *controlNo = [self.touchControls objectForKey:touch];
            if (controlNo) {
                [self releaseControlVisuals:controlNo.integerValue];
                [self.touchControls removeObjectForKey:touch];
            }
            if ([self.mouseTouches containsObject:touch]) {
                [VirtualKeys mouseButton:1 pressed:NO];
                [self.mouseTouches removeObject:touch];
            }
            continue;
        }

        CGPoint p = [touch locationInView:self];

        // D-pad finger: keeps steering until it lifts, even if it drifts out.
        if (touch == self.padTouch ||
            (self.padTouch == nil && phase == BvnTouchPhaseBegan && [self padContainsPoint:p])) {
            self.padTouch = touch;
            [self updatePadForPoint:p];
            continue;
        }

        BvnControlLayout *hit = [self layoutAtPoint:p];
        NSNumber *previous = [self.touchControls objectForKey:touch];
        BvnControl previousControl = previous ? previous.integerValue : BvnControlNone;

        if (hit) {
            // Control touch (including a slide from the mouse zone into one).
            if ([self.mouseTouches containsObject:touch]) {
                [VirtualKeys mouseButton:1 pressed:NO];
                [self.mouseTouches removeObject:touch];
            }
            if (previousControl != BvnControlNone && previousControl != hit.control) {
                [self releaseControlVisuals:previousControl];
            }
            [self setControlPressed:YES forLayout:hit];
            [self.touchControls setObject:@(hit.control) forKey:touch];
            continue;
        }

        // Not on any control: leave it, then emulate a mouse for the MUSOU
        // world map and any mouse-driven screen.
        if (previousControl != BvnControlNone) {
            [self releaseControlVisuals:previousControl];
            [self.touchControls removeObjectForKey:touch];
        }
        if (![self.mouseTouches containsObject:touch]) {
            [self.mouseTouches addObject:touch];
            [self sendMouse:p];
            [VirtualKeys mouseButton:1 pressed:YES];
        } else if (phase == BvnTouchPhaseMoved) {
            [self sendMouse:p];
        }
    }
}

- (void)sendMouse:(CGPoint)p {
    const CGFloat scale = self.mouseScale > 0 ? self.mouseScale : self.contentScaleFactor;
    [VirtualKeys mouseMoveX:p.x * scale y:p.y * scale];
}

@end