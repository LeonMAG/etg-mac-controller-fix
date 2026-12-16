// BridgeProbe: loads ProConBridge the way the game does (an x86_64 process, so under
// Rosetta on Apple Silicon) and prints what it reads. Tests the bridge without the game.
//
// Usage: BridgeProbe <path/to/ProConBridge.bundle> [--seconds N] [--lights] [--rumble]
//   --seconds N  print button and stick changes for N seconds (default 0: just list controllers)
//   --lights     cycle each controller's player lights through players 1-4
//   --rumble     rumble each controller's left side, then its right side
//
// Exit status: 0 if at least one Nintendo controller was found, 3 if none, 1 on errors.
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <math.h>

#define STRIDE 24
#define MAX_CONTROLLERS 4

typedef int (*InitFn)(void);
typedef int (*PollFn)(float*, int);
typedef int (*SetPlayerFn)(int, int);
typedef int (*SetVibrationFn)(int, float, float);
typedef int (*DescribeFn)(char*, int);

static void Pump(double seconds) {
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

// Buffer slots of PCB_Poll, named by the letters printed on a Nintendo controller.
// GameController reports face buttons by position, Xbox style, so slot 5 (GC "A", bottom)
// is the button labelled B, and so on.
static const struct { int slot; const char* name; } kButtons[] = {
    { 6, "A" }, { 5, "B" }, { 8, "X" }, { 7, "Y" },
    { 9, "L" }, { 10, "R" }, { 11, "ZL" }, { 12, "ZR" },
    { 13, "Up" }, { 14, "Down" }, { 15, "Left" }, { 16, "Right" },
    { 17, "L3" }, { 18, "R3" }, { 19, "+" }, { 20, "-" }, { 21, "Home" },
};

static NSString* Describe(const float* o) {
    NSMutableString* s = [NSMutableString stringWithFormat:@"#%d", (int)o[0]];
    for (size_t i = 0; i < sizeof kButtons / sizeof kButtons[0]; i++)
        if (o[kButtons[i].slot] > 0.5f) [s appendFormat:@" %s", kButtons[i].name];
    // Sticks rounded to 0.1 so tiny drift doesn't flood the output.
    [s appendFormat:@" | left (%.1f, %.1f) right (%.1f, %.1f)",
        roundf(o[1] * 10) / 10, roundf(o[2] * 10) / 10, roundf(o[3] * 10) / 10, roundf(o[4] * 10) / 10];
    return s;
}

int main(int argc, char** argv) {
    @autoreleasepool {
        if (argc < 2) {
            fprintf(stderr, "usage: BridgeProbe <ProConBridge.bundle> [--seconds N] [--lights] [--rumble]\n");
            return 1;
        }
        double seconds = 0;
        BOOL lights = NO, rumble = NO;
        for (int i = 2; i < argc; i++) {
            if (strcmp(argv[i], "--seconds") == 0 && i + 1 < argc) seconds = atof(argv[++i]);
            else if (strcmp(argv[i], "--lights") == 0) lights = YES;
            else if (strcmp(argv[i], "--rumble") == 0) rumble = YES;
            else { fprintf(stderr, "unknown option: %s\n", argv[i]); return 1; }
        }

        NSString* path = [NSString stringWithUTF8String:argv[1]];
        if ([path.pathExtension isEqualToString:@"bundle"])
            path = [path stringByAppendingPathComponent:@"Contents/MacOS/ProConBridge"];
        void* handle = dlopen(path.fileSystemRepresentation, RTLD_NOW);
        if (handle == NULL) { fprintf(stderr, "could not load the bridge: %s\n", dlerror()); return 1; }
        InitFn init = (InitFn)dlsym(handle, "PCB_Init");
        PollFn poll = (PollFn)dlsym(handle, "PCB_Poll");
        SetPlayerFn setPlayer = (SetPlayerFn)dlsym(handle, "PCB_SetPlayer");
        SetVibrationFn setVibration = (SetVibrationFn)dlsym(handle, "PCB_SetVibration");
        DescribeFn describe = (DescribeFn)dlsym(handle, "PCB_Describe");
        if (!init || !poll || !setPlayer || !setVibration || !describe) {
            fprintf(stderr, "the bridge is missing an export (PCB_Init, PCB_Poll, PCB_SetPlayer, PCB_SetVibration or PCB_Describe)\n");
            return 1;
        }

        // GameController delivers its events through the main run loop, as in the game.
        [NSApplication sharedApplication];
        init();
        Pump(1.5);

        char text[4096];
        int seen = describe(text, sizeof text);
        printf("GameController sees %d controller(s): %s\n", seen, text);

        float buffer[STRIDE * MAX_CONTROLLERS];
        int count = poll(buffer, MAX_CONTROLLERS);
        printf("Nintendo controllers read by the bridge: %d\n", count);
        for (int i = 0; i < count; i++) {
            const float* o = buffer + i * STRIDE;
            float battery = o[22];
            if (battery >= 0) printf("  #%d battery %.0f%%\n", (int)o[0], battery * 100);
            else printf("  #%d battery unknown\n", (int)o[0]);
        }

        if (lights) {
            for (int i = 0; i < count; i++) {
                int ident = (int)buffer[i * STRIDE];
                for (int player = 1; player <= 4; player++) {
                    printf("  #%d lights: player %d\n", ident, player);
                    setPlayer(ident, player);
                    Pump(0.7);
                }
                setPlayer(ident, i + 1);
            }
        }

        if (rumble) {
            for (int i = 0; i < count; i++) {
                int ident = (int)buffer[i * STRIDE];
                printf("  #%d rumble left: %s\n", ident, setVibration(ident, 0.8f, 0) ? "ok" : "not supported");
                Pump(0.6);
                printf("  #%d rumble right: %s\n", ident, setVibration(ident, 0, 0.8f) ? "ok" : "not supported");
                Pump(0.6);
                setVibration(ident, 0, 0);
                Pump(0.3);
            }
        }

        if (seconds > 0) {
            printf("Press buttons and move the sticks (%.0f s)...\n", seconds);
            NSMutableDictionary<NSNumber*, NSString*>* last = [NSMutableDictionary dictionary];
            NSDate* end = [NSDate dateWithTimeIntervalSinceNow:seconds];
            while ([end timeIntervalSinceNow] > 0) {
                Pump(1.0 / 60);
                int n = poll(buffer, MAX_CONTROLLERS);
                for (int i = 0; i < n; i++) {
                    const float* o = buffer + i * STRIDE;
                    NSString* line = Describe(o);
                    NSNumber* key = @((int)o[0]);
                    if (![last[key] isEqualToString:line]) {
                        printf("  %s\n", line.UTF8String);
                        fflush(stdout);
                        last[key] = line;
                    }
                }
            }
        }
        return count > 0 ? 0 : 3;
    }
}
