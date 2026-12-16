# Architecture

How the mod gets a Nintendo Switch Pro Controller from macOS into Enter the Gungeon. For the facts about the game's code that this relies on, see [GAME-INTERNALS.md](GAME-INTERNALS.md).

## Why a bridge is needed

Enter the Gungeon reads controllers through InControl, an input library that reads raw HID devices, either through Unity's legacy input or through its own IOKit code.

Since macOS 11, Apple's GameController framework takes over the Switch Pro Controller (USB vendor `0x057E`, product `0x2009`) and switches it to a proprietary full report mode. From then on, the HID device the system exposes contains only opaque vendor reports (report IDs such as 33, 48 and 63) with no buttons or axes a HID reader can find. The game lists the controller, but it can't read it.

GameController itself reads the controller fine, including in an x86_64 process under Rosetta. So the mod reads the controller through GameController and hands the state to InControl.

## The parts

```
 Pro Controller
      |  Bluetooth or USB
 macOS GameController framework
      |  GCController, GCExtendedGamepad, GCDeviceHaptics
 ProConBridge.bundle  (Objective-C, x86_64, loaded by Unity as a native plugin)
      |  PCB_Poll(float* buffer)        PCB_SetPlayer, PCB_SetVibration
 ProConMod.dll  (C#, runs in the game's Mono)
      |  ProConDeviceManager  ->  ProConDevice : InControl.InputDevice
 InControl.InputManager  ->  the game's player actions (shoot, dodge, pause...)
```

| Part | Source | Built by | Installed to |
| --- | --- | --- | --- |
| Native bridge | `src/ProConBridge/ProConBridge.m` | `build_bridge` in `scripts/common.sh` | `EtG_OSX.app/Contents/Plugins/ProConBridge.bundle` |
| Mod | `src/ProConMod/ProConMod.cs` | `build_mod` | `EtG_OSX.app/Contents/Resources/Data/Managed/ProConMod.dll` |
| Patcher | `src/Patcher/Program.cs` | `build_patcher` | Not installed; it patches `Managed/Assembly-CSharp.dll` |

Unity finds the bridge by name: `[DllImport("ProConBridge")]` loads `Contents/Plugins/ProConBridge.bundle/Contents/MacOS/ProConBridge`. The bundle needs no `Info.plist`, like the game's own `InControlNative.bundle`.

## Startup

1. The game starts InControl, which runs `InControl.InputManager.SetupInternal()`.
2. The patched end of `SetupInternal` runs, in effect:
   ```csharp
   Type t = Type.GetType("ProConMod.Bootstrap, ProConMod");
   if (t != null) t.GetMethod("Init").Invoke(null, null);
   ```
   If `ProConMod.dll` is missing, `t` is null and the game carries on without the mod.
3. `Bootstrap.Init()` registers a `ProConDeviceManager` with `InputManager.AddDeviceManager`. It catches every exception and logs it.
4. The `ProConDeviceManager` constructor calls `PCB_Init()`. If the bridge can't load, the manager logs an error and stays inactive.

InControl runs `SetupInternal` again if it's reset, and `Init` then registers a fresh manager. `ProConDeviceManager.Destroy()` stops rumble and detaches its devices.

## Every frame

InControl calls `ProConDeviceManager.Update()`, which:

1. Calls `PCB_Poll`, which fills 24 floats per Nintendo controller (layout below) and returns how many it filled.
2. Attaches a new `ProConDevice` for each controller id it hasn't seen, and detaches the devices whose controller is gone.
3. Copies each controller's floats into its device. InControl then calls `ProConDevice.Update()`, which reports them as InControl controls.
4. Detaches any "unknown" device that Unity's legacy input made from a Pro Controller, so it can't take a player slot.
5. Every half second, updates each controller's player lights (see Co-op below).
6. During the first minute, logs what GameController sees every 10 seconds, for diagnosis.

The bridge picks Nintendo controllers by name: a product category or vendor name containing "Switch", "Pro Controller", "Joy-Con" or "Nintendo", with an extended gamepad profile. Other controllers are left to the game. Each `GCController` object gets a stable id (1, 2, ...) for as long as it stays connected.

## The poll buffer

`PCB_Poll(float* out, int max)` writes `PCB_STRIDE` (24) floats per controller. Buttons are 0 or 1; sticks are -1 to 1 (up and right are positive); triggers are 0 to 1.

| Slot | GameController element | Printed on the controller | InControl control | Default game action |
| --- | --- | --- | --- | --- |
| 0 | Controller id | | | |
| 1, 2 | `leftThumbstick` x, y | Left stick | `LeftStickLeft/Right/Up/Down` | Move |
| 3, 4 | `rightThumbstick` x, y | Right stick | `RightStickLeft/Right/Up/Down` | Aim |
| 5 | `buttonA` (bottom) | B | `Action2` | Dodge roll, cancel |
| 6 | `buttonB` (right) | A | `Action1` | Interact, confirm |
| 7 | `buttonX` (left) | Y | `Action4` | Gun quick equip |
| 8 | `buttonY` (top) | X | `Action3` | Reload |
| 9 | `leftShoulder` | L | `LeftBumper` | Dodge roll |
| 10 | `rightShoulder` | R | `RightBumper` | Shoot |
| 11 | `leftTrigger` | ZL | `LeftTrigger` | Map |
| 12 | `rightTrigger` | ZR | `RightTrigger` | Use item |
| 13–16 | `dpad` up, down, left, right | D-pad | `DPadUp/Down/Left/Right` | Items and guns |
| 17, 18 | `leftThumbstickButton`, `rightThumbstickButton` | Stick clicks | `LeftStickButton`, `RightStickButton` | |
| 19 | `buttonMenu` | + | `Start` | Pause |
| 20 | `buttonOptions` | − | `Back` | Equipment menu |
| 21 | `buttonHome` | Home | `Home` | |
| 22 | `battery.batteryLevel` | | | 0 to 1, or -1 if unknown (diagnostics only) |
| 23 | Reserved | | | |

"Default game action" is the Recommended preset; [GAME-INTERNALS.md](GAME-INTERNALS.md#default-bindings) lists the presets.

GameController names face buttons by position, Xbox style, so its `buttonA` is the bottom button, which Nintendo labels B. ProConMod maps by the printed letter: pressing A gives `Action1`, which the game shows as "A". The patcher swaps the game's Switch button icons, which were drawn by position, so they match.

## Co-op and player lights

In co-op the game doesn't follow which controller a player picked up. It gives player N the device at a fixed index of `InputManager.Devices`, through `GameOptions.PlayerIDtoDeviceIndexMap` (player 1 → index 0, player 2 → index 1 unless the Controller Port option or player 2 joining changes it).

InControl keeps that list sorted by `InputDevice.SortOrder`, with an unstable sort. Devices with equal values can swap places on any attach or detach, which would swap the players' controllers. So each `ProConDevice` gets `SortOrder = 500 + id`: distinct and stable. InControl gives Unity joystick devices `100 +` their joystick number and native devices `1000 +` their handle, so 500 + id never collides with either.

Every half second, the manager works out which player each controller's index belongs to and lights the controller's player LEDs to match (`PCB_SetPlayer`, which sets `GCController.playerIndex`). A controller no player uses shows no light.

## Rumble

The game rumbles a device through `InputDevice.Vibrate(left, right)`. `ProConDevice` overrides it and calls `PCB_SetVibration(id, left, right)`, skipping changes smaller than 0.01.

In the bridge, each side of the controller is one `PCBMotor`: a Core Haptics engine created with `GCDeviceHaptics.createEngineWithLocality:` for the left or right handle. The motor plays a looping continuous haptic event and changes its intensity with a dynamic parameter, so a change takes effect at once without restarting a pattern. An intensity of zero stops the player. If the system stops or resets the engine, the motor drops it and builds a new one on the next request.

## The patcher

`Patcher status <dll>` answers one of:

- `original`: an unmodified file with exactly the code the patches expect.
- `patched`: the hook is present.
- `unsupported`: anything else. The installer then stops without changing anything.

`Patcher patch <original> <output>` makes three changes:

| Change | Method | What it does |
| --- | --- | --- |
| Hook | `InControl.InputManager.SetupInternal` | Before its final `ldc.i4.1; ret`, loads `ProConMod.Bootstrap.Init` by reflection (see Startup). |
| Face button icons | `UIControllerButtonHelper.GetControllerButtonSpriteName` | Swaps the strings `switch_a` ↔ `switch_b` and `switch_x` ↔ `switch_y` (exactly four expected). |
| − icon | Same method | Adds at the start: if the control is `Back` and the icon style is Switch, return `switch_minus`. The game otherwise shows no icon for Back with Switch icons. |

The hook imports `System.Type` and `System.Reflection.MethodBase` from the game's own `mscorlib`, so the patched file references exactly the assemblies the original does.

## The installer

`install.sh`:

1. Finds the game and refuses to run while it's running.
2. Builds the bridge and the patcher.
3. Checks `Assembly-CSharp.dll` with `Patcher status`:
   - `original`: copies it to `Assembly-CSharp.dll.orig` as the backup.
   - `patched`: requires a backup that is itself `original`, and reinstalls from it.
   - `unsupported`: stops.
4. Compiles `ProConMod.dll` against the verified backup and the game's other assemblies.
5. Patches the backup into a temporary file in the same folder, then moves it over `Assembly-CSharp.dll` in one step.
6. Copies `ProConMod.dll` and `ProConBridge.bundle` into the game.

Builds are deterministic: the same source and game give byte-identical `ProConMod.dll` and patched `Assembly-CSharp.dll`. `scripts/test-install.sh` checks this, along with the failure cases.

`uninstall.sh` moves the backup back over a patched `Assembly-CSharp.dll` (or drops a stale backup if the launcher already restored the file), then removes the mod's two files.
