// Autoplay para Beach Volley de Pou 1.4.125 (solo contra la CPU)
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>

static BOOL autoOn = NO;
static UIButton *button;
static CFTimeInterval lastFrame, lastJump;
static void (*origUpdate)(id, SEL, double);

static id obj(id o, const char *n) {
    Ivar v = class_getInstanceVariable(object_getClass(o), n);
    return v ? object_getIvar(o, v) : nil;
}
static float num(id o, const char *n) {
    Ivar v = class_getInstanceVariable(object_getClass(o), n);
    return v ? *(float *)((uint8_t *)(__bridge void *)o + ivar_getOffset(v)) : 0;
}
// b2Body: posicion en bytes 12 y 16
static BOOL position(id body, float *x, float *y) {
    if (!body) return NO;
    uint8_t *b = ((void *(*)(id, SEL))objc_msgSend)(body, sel_registerName("getBody"));
    if (!b) return NO;
    *x = *(float *)(b + 12);
    *y = *(float *)(b + 16);
    return YES;
}
static void flag(id c, const char *sel, BOOL v) {
    ((void (*)(id, SEL, BOOL))objc_msgSend)(c, sel_registerName(sel), v);
}
static void act(id game, const char *sel, id c) {
    ((void (*)(id, SEL, id))objc_msgSend)(game, sel_registerName(sel), c);
}

static int lastDir;          // -1 izquierda, 1 derecha, 0 quieto
static char info[96];        // datos para diagnosticar

static void move(id game, id me, int dir) {
    if (dir != lastDir) {    // detener solo al cambiar, no en cada cuadro
        if (lastDir < 0) act(game, "stopLeftMovement:", me);
        if (lastDir > 0) act(game, "stopRightMovement:", me);
        lastDir = dir;
    }
    if (dir) {
        flag(me, "setInputLeft:", dir < 0);
        flag(me, "setInputRight:", dir > 0);
    }
}

static void play(id game) {
    if (!obj(game, "_cpuPlayer")) return;              // nada en multijugador
    id me = obj(game, "_myCharacter");
    id ball = obj(game, "_ball");
    if (!me || !ball) return;
    float bx, by, px, py;
    if (!position(obj(ball, "body"), &bx, &by)) return;
    if (!position(obj(me, "body"), &px, &py)) return;
    uint8_t *b = ((void *(*)(id, SEL))objc_msgSend)(obj(ball, "body"), sel_registerName("getBody"));
    float vx = *(float *)(b + 64);                     // velocidad del balon

    float mid = num(game, "_physicalGameAreaMidwidth"); // la red esta en el centro
    if (mid <= 0) return;
    float side = px < mid ? -1 : 1;
    float future = bx + vx * 0.25f;                    // a donde va el balon
    BOOL mine = (future - mid) * side > 0;
    float target = mine ? future + side * mid * 0.06f : mid + side * mid * 0.5f;
    float dx = target - px;
    int dir = dx > mid * 0.03f ? 1 : (dx < -mid * 0.03f ? -1 : 0);
    move(game, me, dir);
    snprintf(info, sizeof info, "ON  P %.1f  B %.1f  R %.1f  D %d", px, bx, mid, dir);

    float unit = fabsf(num(game, "_jumpHeight"));
    if (unit <= 0) unit = 1;
    CFTimeInterval now = CACurrentMediaTime();
    if ((bx - mid) * side > 0 && fabsf(bx - px) < unit * 0.5f && fabsf(by - py) < unit * 1.6f && now - lastJump > 0.6) {
        act(game, "jumpCharacter:", me);
        lastJump = now;
    }
}

@interface AVButton : NSObject @end
@implementation AVButton
+ (void)tap {
    autoOn = !autoOn;
    [button setTitle:autoOn ? @"AUTO ON" : @"AUTO OFF" forState:UIControlStateNormal];
}
@end

static void showButton(void) {
    UIWindow *w = UIApplication.sharedApplication.keyWindow;
    if (!w) return;
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.backgroundColor = UIColor.whiteColor;
        button.layer.cornerRadius = 8;
        button.frame = CGRectMake(w.bounds.size.width / 2 - 120, w.bounds.size.height - 50, 240, 36);
        [button setTitle:@"AUTO OFF" forState:UIControlStateNormal];
        [button addTarget:AVButton.class action:@selector(tap) forControlEvents:UIControlEventTouchUpInside];
    }
    if (button.superview != w) [w addSubview:button];
    button.hidden = NO;
}

static void newUpdate(id self, SEL _cmd, double t) {
    lastFrame = CACurrentMediaTime();
    showButton();
    if (autoOn) {
        play(self);
        [button setTitle:[NSString stringWithUTF8String:info] forState:UIControlStateNormal];
    }
    else if (lastDir) {
        id me = obj(self, "_myCharacter");
        if (me) move(self, me, 0);                     // al apagar, se detiene
    }
    origUpdate(self, _cmd, t);
}

__attribute__((constructor)) static void start(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        Method m = class_getInstanceMethod(objc_getClass("BeachVolleyView"), sel_registerName("updateGame:"));
        if (!m) return;
        origUpdate = (void *)method_setImplementation(m, (IMP)newUpdate);
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *x) {
            if (CACurrentMediaTime() - lastFrame > 0.5) button.hidden = YES;
        }];
    });
}
