// Autoplay para Beach Volley de Pou 1.4.125 (solo contra la CPU)
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>

static BOOL autoOn = NO;
static UIButton *button;
static CFTimeInterval lastFrame;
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

static BOOL yes(id o, const char *n) {
    Ivar v = class_getInstanceVariable(object_getClass(o), n);
    return v ? *(BOOL *)((uint8_t *)(__bridge void *)o + ivar_getOffset(v)) : NO;
}
static double num2(id o, const char *n) {
    Ivar v = class_getInstanceVariable(object_getClass(o), n);
    return v ? *(double *)((uint8_t *)(__bridge void *)o + ivar_getOffset(v)) : 0;
}

// Igual que la IA: marca las entradas izquierda / derecha / parar
static void move(id me, int dir) {
    if (!dir) flag(me, "setInputStopLeftOrRight:", YES);
    flag(me, "setInputLeft:", dir < 0);
    flag(me, "setInputRight:", dir > 0);
    lastDir = dir;
}

// Copia de la IA del rival (updateGame:), reflejada a tu lado
static void play(id game) {
    if (!obj(game, "_cpuPlayer")) return;              // nada en multijugador
    id me = obj(game, "_myCharacter");
    id ball = obj(game, "_ball");
    if (!me || !ball) return;
    if (yes(game, "_waitingForNewRound") || yes(game, "_waitingForGameOver")) return;
    float bx, by, px, py;
    if (!position(obj(ball, "body"), &bx, &by)) return;
    if (!position(obj(me, "body"), &px, &py)) return;
    uint8_t *b = ((void *(*)(id, SEL))objc_msgSend)(obj(ball, "body"), sel_registerName("getBody"));
    float vx = *(float *)(b + 64), vy = *(float *)(b + 68);

    float W = num(game, "_physicalGameAreaWidth");
    if (W <= 0) return;
    BOOL mirror = yes(game, "_iAmOnLeft");             // la IA esta escrita para la derecha
    if (mirror) { bx = W - bx; px = W - px; vx = -vx; }

    static float target;
    static BOOL committed;                             // va a un punto calculado
    static CFTimeInterval serveAt;
    CFTimeInterval now = CACurrentMediaTime();
    float zone = num(game, "_aiBallActiveZoneStartX");
    float home = num(game, "_aiIdleCenterX");

    if (yes(game, "_ballNotYetShot")) {                // saque
        committed = NO;
        target = home;
        move(me, 0);
        if (bx > zone) {
            if (!serveAt) serveAt = now + 0.7;
            else if (now > serveAt) { act(game, "jumpCharacter:", me); serveAt = now + 1.0; }
        }
        snprintf(info, sizeof info, "V7  saque");
        return;
    }
    serveAt = 0;

    if (bx <= zone) {                                  // balon rival: volver al centro
        target = home;
        committed = NO;
    } else {
        float offset = px < bx ? 0.300000f : 0.200000f;       // mismas distancias que la IA
        if (!committed) target = bx + offset;          // perseguir el balon

        float h = num(game, "_jumpHeight");
        float g = num(game, "_gravity");
        if (by >= h) {
            if (vy < 6 && g > 0) {                     // nivel 3 de la IA
                float disc = vy * vy - 2 * g * (h - by);
                double t = (sqrt(disc > 0 ? disc : 0) + vy) / g;
                if (t < num2(game, "_aiTimeToReachJumpHeight")) {
                    float x = bx + (float)t * vx;      // donde estara el balon
                    if (x < W) act(game, "jumpCharacter:", me);
                    else x = W - (x - W);              // rebote en la pared
                    target = x + offset;
                    committed = YES;
                }
            }
        } else {
            act(game, "jumpCharacter:", me);
        }
    }

    float dx = target - px;
    int dir = fabsf(dx) >= 0.1f ? (dx > 0 ? 1 : -1) : 0;
    if (!dir) committed = NO;
    move(me, mirror ? -dir : dir);
    snprintf(info, sizeof info, "V7  P %.1f  B %.1f  O %.1f", px, bx, target);
}

@interface AVButton : NSObject @end
@implementation AVButton
+ (void)tap {
    autoOn = !autoOn;
    snprintf(info, sizeof info, "V7 sin datos");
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
        if (me) move(me, 0);                     // al apagar, se detiene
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
