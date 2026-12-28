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

// Simula el vuelo del balon (con rebotes) hasta la altura de golpe
static float landing(float x, float y, float vx, float vy, float g, float hitY, float mid, float r) {
    float sg = g > 0 ? 1 : -1;                         // signo hacia abajo
    float dt = 1.0f / 120;
    for (int i = 0; i < 480; i++) {
        vy += g * dt;
        x += vx * dt;
        y += vy * dt;
        if (x < r)           { x = r;           vx = fabsf(vx); }
        if (x > 2 * mid - r) { x = 2 * mid - r; vx = -fabsf(vx); }
        if (vy * sg > 0 && (y - hitY) * sg >= 0) break;
    }
    return x;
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
    float vx = *(float *)(b + 64), vy = *(float *)(b + 68);
    float mid = num(game, "_physicalGameAreaMidwidth");
    if (mid <= 0) return;
    // el balon esta casi siempre encima del Pou: de ahi sale hacia donde es "abajo"
    static float sg = 1;
    if (fabsf(py - by) > mid * 0.3f) sg = py > by ? 1 : -1;
    float g = fabsf(num(game, "_gravity")) * sg;
    BOOL known = fabsf(g) > 0.5f && fabsf(g) < 200;    // si no, usar el metodo de la v2
    float side = px < mid ? -1 : 1;                    // lado de tu Pou
    float r = mid * 0.065f;                            // radio aproximado del balon
    BOOL still = fabsf(vx) + fabsf(vy) < 0.01f;        // balon sin lanzar
    float land = still ? bx : !known ? bx + vx * 0.25f : landing(bx, by, vx, vy, g, py - sg * mid * 0.15f, mid, r);
    BOOL mine = (land - mid) * side > 0;

    // colocarse un poco detras del punto de caida; mas si esta lejos de la red
    static float extra;
    float depth = fabsf(land - mid) / mid;
    float target = mine ? land + side * mid * (0.04f + 0.05f * depth + extra)
                        : mid + side * mid * 0.5f;
    float lo = side < 0 ? r : mid + r, hi = side < 0 ? mid - r : 2 * mid - r;
    target = fminf(fmaxf(target, lo), hi);

    float dx = target - px;
    int dir = dx > mid * 0.02f ? 1 : (dx < -mid * 0.02f ? -1 : 0);

    // si quiere moverse y no avanza, reiniciar el movimiento
    static float oldX;
    static CFTimeInterval movedAt;
    CFTimeInterval now = CACurrentMediaTime();
    if (!dir || fabsf(px - oldX) > mid * 0.005f) { oldX = px; movedAt = now; }
    if (dir && now - movedAt > 0.25) { move(game, me, 0); movedAt = now; }
    else move(game, me, dir);
    snprintf(info, sizeof info, "V4  P %.1f  B %.1f  C %.1f  D %d", px, bx, land, dir);

    float unit = fabsf(num(game, "_jumpHeight"));
    if (unit <= 0) unit = 1;
    BOOL falling = still || vy * sg > 0;
    if ((bx - mid) * side > 0 && falling && fabsf(bx - px) < mid * 0.16f &&
        fabsf(by - py) < unit * 1.6f && now - lastJump > 0.45) {
        act(game, "jumpCharacter:", me);
        lastJump = now;
        extra = ((int)arc4random_uniform(7) - 3) * mid * 0.01f / mid;  // variar el tiro
    }
}

@interface AVButton : NSObject @end
@implementation AVButton
+ (void)tap {
    autoOn = !autoOn;
    snprintf(info, sizeof info, "V4 sin datos");
    [button setTitle:autoOn ? @"AUTO ON" : @"AUTO OFF" forState:UIControlStateNormal];
}
@end

static void showButton(void) {
    UIWindow *w = UIApplication.sharedApplication.keyWindow;
    if (!w) return;
    if (!button) {
        button = [UIButton buttonWithType:UIButtonTypeCustom];
        [button setTitleColor:UIColor.blueColor forState:UIControlStateNormal];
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
