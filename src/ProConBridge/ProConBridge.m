// ProConBridge: reads Nintendo controllers through Apple's GameController framework
// and exposes them to Enter the Gungeon (Mono, x86_64 under Rosetta) as plain C calls.
// It also drives the controllers' player lights and rumble.
#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#import <CoreHaptics/CoreHaptics.h>

#define PCB_EXPORT __attribute__((visibility("default")))
#define PCB_STRIDE 24

// One rumble motor (one handle of the controller), driven by a looping continuous
// haptic pattern whose intensity is changed on the fly.
@interface PCBMotor : NSObject
- (instancetype)initWithController:(GCController*)controller locality:(GCHapticsLocality)locality;
- (void)setIntensity:(float)intensity;
- (void)stop;
@end

@implementation PCBMotor {
    __weak GCController* _controller;
    GCHapticsLocality _locality;
    CHHapticEngine* _engine;
    id<CHHapticAdvancedPatternPlayer> _player;
    BOOL _running;
    BOOL _failed;
    float _current;
}

- (instancetype)initWithController:(GCController*)controller locality:(GCHapticsLocality)locality {
    if ((self = [super init])) { _controller = controller; _locality = locality; }
    return self;
}

- (BOOL)ensurePlayer {
    if (_player) return YES;
    if (_failed) return NO;
    GCController* controller = _controller;
    if (controller.haptics == nil || ![controller.haptics.supportedLocalities containsObject:_locality]) { _failed = YES; return NO; }
    _engine = [controller.haptics createEngineWithLocality:_locality];
    if (_engine == nil) { _failed = YES; return NO; }
    _engine.playsHapticsOnly = YES;
    __weak PCBMotor* weakSelf = self;
    _engine.stoppedHandler = ^(CHHapticEngineStoppedReason reason) { [weakSelf engineLost]; };
    _engine.resetHandler = ^{ [weakSelf engineLost]; };
    NSError* error = nil;
    CHHapticEvent* event = [[CHHapticEvent alloc]
        initWithEventType:CHHapticEventTypeHapticContinuous
               parameters:@[ [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticIntensity value:1.0f],
                             [[CHHapticEventParameter alloc] initWithParameterID:CHHapticEventParameterIDHapticSharpness value:0.4f] ]
             relativeTime:0
                 duration:30.0];
    CHHapticPattern* pattern = [[CHHapticPattern alloc] initWithEvents:@[ event ] parameters:@[] error:&error];
    if (pattern == nil || ![_engine startAndReturnError:&error]) { _engine = nil; _failed = YES; return NO; }
    _player = [_engine createAdvancedPlayerWithPattern:pattern error:&error];
    if (_player == nil) { [_engine stopWithCompletionHandler:nil]; _engine = nil; _failed = YES; return NO; }
    _player.loopEnabled = YES;
    return YES;
}

- (void)engineLost {
    // The system stopped or reset the engine: rebuild it on the next request.
    _player = nil;
    _engine = nil;
    _running = NO;
    _current = 0;
}

- (void)setIntensity:(float)intensity {
    if (intensity < 0) intensity = 0;
    if (intensity > 1) intensity = 1;
    if (fabsf(intensity - _current) < 0.02f && (intensity > 0) == _running) return;
    @try {
        if (intensity <= 0.01f) { [self stop]; return; }
        if (![self ensurePlayer]) return;
        NSError* error = nil;
        if (!_running) {
            [_engine startAndReturnError:&error];
            if (![_player startAtTime:CHHapticTimeImmediate error:&error]) return;
            _running = YES;
        }
        CHHapticDynamicParameter* p = [[CHHapticDynamicParameter alloc]
            initWithParameterID:CHHapticDynamicParameterIDHapticIntensityControl value:intensity relativeTime:0];
        [_player sendParameters:@[ p ] atTime:CHHapticTimeImmediate error:&error];
        _current = intensity;
    } @catch (NSException* e) {
        [self engineLost];
    }
}

- (void)stop {
    if (_running && _player) {
        @try { [_player stopAtTime:CHHapticTimeImmediate error:nil]; } @catch (NSException* e) {}
    }
    _running = NO;
    _current = 0;
}
@end

@interface PCBEntry : NSObject
@property(nonatomic) int ident;
@property(nonatomic, strong) PCBMotor* left;
@property(nonatomic, strong) PCBMotor* right;
@end
@implementation PCBEntry
@end

static NSMapTable<GCController*, PCBEntry*>* gEntries;
static int gNextId = 1;
static int gInited = 0;

static int IsNintendo(GCController* c) {
    NSString* all = [NSString stringWithFormat:@"%@ %@", c.productCategory ?: @"", c.vendorName ?: @""];
    for (NSString* needle in @[ @"Switch", @"Pro Controller", @"Joy-Con", @"Nintendo" ])
        if ([all rangeOfString:needle options:NSCaseInsensitiveSearch].location != NSNotFound) return 1;
    return 0;
}

static PCBEntry* EntryFor(GCController* c) {
    PCBEntry* e = [gEntries objectForKey:c];
    if (e == nil) {
        e = [PCBEntry new];
        e.ident = gNextId++;
        e.left = [[PCBMotor alloc] initWithController:c locality:GCHapticsLocalityLeftHandle];
        e.right = [[PCBMotor alloc] initWithController:c locality:GCHapticsLocalityRightHandle];
        [gEntries setObject:e forKey:c];
    }
    return e;
}

static GCController* ControllerWithId(int ident) {
    for (GCController* c in GCController.controllers) {
        PCBEntry* e = [gEntries objectForKey:c];
        if (e != nil && e.ident == ident) return c;
    }
    return nil;
}

static float B(GCControllerButtonInput* b) { return (b != nil && b.pressed) ? 1.0f : 0.0f; }

PCB_EXPORT int PCB_Init(void) {
    if (gInited) return 1;
    gInited = 1;
    gEntries = [NSMapTable weakToStrongObjectsMapTable];
    GCController.shouldMonitorBackgroundEvents = YES;
    // Touch the controller list so the framework starts discovery.
    (void)GCController.controllers;
    return 1;
}

// Fills `out` with PCB_STRIDE floats per Nintendo controller and returns the count.
// Layout: 0 id | 1 lx 2 ly 3 rx 4 ry | 5 A(bottom) 6 B(right) 7 X(left) 8 Y(top)
// 9 L 10 R 11 ZL 12 ZR | 13 up 14 down 15 left 16 right | 17 L3 18 R3
// 19 plus(menu) 20 minus(options) 21 home | 22 battery level (0-1, -1 unknown) | 23 reserved
PCB_EXPORT int PCB_Poll(float* out, int maxControllers) {
    if (!gInited) PCB_Init();
    int n = 0;
    @autoreleasepool {
        for (GCController* c in GCController.controllers) {
            if (n >= maxControllers) break;
            if (!IsNintendo(c)) continue;
            GCExtendedGamepad* g = c.extendedGamepad;
            if (g == nil) continue;
            PCBEntry* e = EntryFor(c);
            float* o = out + n * PCB_STRIDE;
            for (int i = 0; i < PCB_STRIDE; i++) o[i] = 0;
            o[0] = (float)e.ident;
            o[1] = g.leftThumbstick.xAxis.value;  o[2] = g.leftThumbstick.yAxis.value;
            o[3] = g.rightThumbstick.xAxis.value; o[4] = g.rightThumbstick.yAxis.value;
            o[5] = B(g.buttonA); o[6] = B(g.buttonB); o[7] = B(g.buttonX); o[8] = B(g.buttonY);
            o[9] = B(g.leftShoulder); o[10] = B(g.rightShoulder);
            o[11] = g.leftTrigger.value; o[12] = g.rightTrigger.value;
            o[13] = B(g.dpad.up); o[14] = B(g.dpad.down); o[15] = B(g.dpad.left); o[16] = B(g.dpad.right);
            o[17] = B(g.leftThumbstickButton); o[18] = B(g.rightThumbstickButton);
            o[19] = B(g.buttonMenu); o[20] = B(g.buttonOptions); o[21] = B(g.buttonHome);
            o[22] = c.battery != nil ? c.battery.batteryLevel : -1.0f;
            n++;
        }
    }
    return n;
}

// Lights the controller's player LEDs: player 1-4, or 0 for none.
PCB_EXPORT int PCB_SetPlayer(int ident, int player) {
    GCController* c = ControllerWithId(ident);
    if (c == nil) return 0;
    c.playerIndex = (player >= 1 && player <= 4) ? (GCControllerPlayerIndex)(player - 1) : GCControllerPlayerIndexUnset;
    return 1;
}

// Rumble, 0-1 for each handle. Returns 1 if the controller supports it.
PCB_EXPORT int PCB_SetVibration(int ident, float left, float right) {
    GCController* c = ControllerWithId(ident);
    if (c == nil || c.haptics == nil) return 0;
    PCBEntry* e = [gEntries objectForKey:c];
    [e.left setIntensity:left];
    [e.right setIntensity:right];
    return 1;
}

// Diagnostic: writes a description of every controller the framework sees.
PCB_EXPORT int PCB_Describe(char* buf, int len) {
    if (!gInited) PCB_Init();
    NSMutableString* s = [NSMutableString string];
    for (GCController* c in GCController.controllers) {
        [s appendFormat:@"[%@ | %@ | ext=%d haptics=%d", c.vendorName, c.productCategory,
            c.extendedGamepad != nil, c.haptics != nil];
        if (c.battery != nil) [s appendFormat:@" battery=%.0f%%", c.battery.batteryLevel * 100];
        [s appendString:@"] "];
    }
    if (len > 0) { strncpy(buf, s.UTF8String, len - 1); buf[len - 1] = 0; }
    return (int)GCController.controllers.count;
}
