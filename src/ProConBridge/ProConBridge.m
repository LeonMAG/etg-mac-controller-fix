// ProConBridge: reads Nintendo controllers through Apple's GameController
// framework and exposes their state to Enter the Gungeon (Mono, x86_64/Rosetta).
#import <Foundation/Foundation.h>
#import <GameController/GameController.h>

#define PCB_STRIDE 24

static NSMapTable<GCController*, NSNumber*>* gIds;
static int gNextId = 1;
static int gInited = 0;

static int IsNintendo(GCController* c) {
    NSString* cat = c.productCategory ?: @"";
    NSString* name = c.vendorName ?: @"";
    NSString* all = [[cat stringByAppendingString:@" "] stringByAppendingString:name];
    return [all rangeOfString:@"Switch" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [all rangeOfString:@"Pro Controller" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [all rangeOfString:@"Joy-Con" options:NSCaseInsensitiveSearch].location != NSNotFound ||
           [all rangeOfString:@"Nintendo" options:NSCaseInsensitiveSearch].location != NSNotFound;
}

static float B(GCControllerButtonInput* b) { return (b != nil && b.pressed) ? 1.0f : 0.0f; }

__attribute__((visibility("default"))) int PCB_Init(void) {
    if (gInited) return 1;
    gInited = 1;
    gIds = [NSMapTable weakToStrongObjectsMapTable];
    if (@available(macOS 11.3, *)) GCController.shouldMonitorBackgroundEvents = YES;
    // Touch the controller list so the framework starts discovery.
    (void)GCController.controllers;
    return 1;
}

// Fills `out` with PCB_STRIDE floats per Nintendo controller; returns the count.
// Layout: 0 id | 1 lx 2 ly 3 rx 4 ry | 5 A(bottom) 6 B(right) 7 X(left) 8 Y(top)
// 9 L 10 R 11 ZL 12 ZR | 13 up 14 down 15 left 16 right | 17 L3 18 R3
// 19 plus(menu) 20 minus(options) 21 home | 22-23 reserved
__attribute__((visibility("default"))) int PCB_Poll(float* out, int maxControllers) {
    if (!gInited) PCB_Init();
    int n = 0;
    @autoreleasepool {
        for (GCController* c in GCController.controllers) {
            if (n >= maxControllers) break;
            if (!IsNintendo(c)) continue;
            GCExtendedGamepad* g = c.extendedGamepad;
            if (g == nil) continue;
            NSNumber* ident = [gIds objectForKey:c];
            if (ident == nil) { ident = @(gNextId++); [gIds setObject:ident forKey:c]; }
            float* o = out + n * PCB_STRIDE;
            for (int i = 0; i < PCB_STRIDE; i++) o[i] = 0;
            o[0] = ident.floatValue;
            o[1] = g.leftThumbstick.xAxis.value;  o[2] = g.leftThumbstick.yAxis.value;
            o[3] = g.rightThumbstick.xAxis.value; o[4] = g.rightThumbstick.yAxis.value;
            o[5] = B(g.buttonA); o[6] = B(g.buttonB); o[7] = B(g.buttonX); o[8] = B(g.buttonY);
            o[9] = B(g.leftShoulder); o[10] = B(g.rightShoulder);
            o[11] = g.leftTrigger.value; o[12] = g.rightTrigger.value;
            o[13] = B(g.dpad.up); o[14] = B(g.dpad.down); o[15] = B(g.dpad.left); o[16] = B(g.dpad.right);
            o[17] = B(g.leftThumbstickButton); o[18] = B(g.rightThumbstickButton);
            o[19] = B(g.buttonMenu); o[20] = B(g.buttonOptions);
            if (@available(macOS 11.0, *)) o[21] = B(g.buttonHome);
            n++;
        }
    }
    return n;
}

// Diagnostic: writes a description of every controller the framework sees.
__attribute__((visibility("default"))) int PCB_Describe(char* buf, int len) {
    if (!gInited) PCB_Init();
    NSMutableString* s = [NSMutableString string];
    for (GCController* c in GCController.controllers)
        [s appendFormat:@"[%@ | %@ | ext=%d] ", c.vendorName, c.productCategory, c.extendedGamepad != nil];
    const char* u = s.UTF8String;
    if (len > 0) { strncpy(buf, u, len - 1); buf[len - 1] = 0; }
    return (int)GCController.controllers.count;
}
