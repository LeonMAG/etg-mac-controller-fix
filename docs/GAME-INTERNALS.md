# Game internals

Facts about Enter the Gungeon's code and files that the mod depends on. Each section says how to check it with `scripts/devtools.sh`, which reads the installed game and changes nothing. When you establish a new fact, add it here with its check.

Everything below was verified on version 2.1.9 from the Epic Games Store. If you find a difference in another version or store, please open an issue.

## Versions and files

| What | Value | Check |
| --- | --- | --- |
| Game | 2.1.9 | `CFBundleShortVersionString` in `EtG_OSX.app/Contents/Info.plist` |
| Engine | Unity 2017.4.27f1, x86_64 only | `lipo -archs EtG_OSX.app/Contents/MacOS/EtG_OSX` |
| Scripting runtime | Mono, .NET 3.5 profile (`mscorlib` 2.0.0.0) | `Managed/mscorlib.dll` |
| Input library | InControl 1.6.17, compiled into `Assembly-CSharp.dll` | `scripts/devtools.sh il InControl.VersionInfo::InControlVersion` |

| Location | Contents |
| --- | --- |
| `EtG_OSX.app/Contents/Resources/Data/Managed/` | The game's .NET assemblies: `Assembly-CSharp.dll` (game code and InControl), `Assembly-CSharp-firstpass.dll`, `UnityEngine*.dll`, `mscorlib.dll`... |
| `EtG_OSX.app/Contents/Plugins/` | Native plugins: `InControlNative.bundle`, Wwise audio bundles. The mod adds `ProConBridge.bundle`. |
| `~/Library/Application Support/Dodge Roll/Enter the Gungeon/` | Settings (`SlotA.options`) and saves. |
| `~/Library/Logs/Unity/Player.log` | The game's log, rewritten at each start. |

## Input setup

InControl starts in `InControl.InputManager.SetupInternal()`, which the mod's hook extends. In this game `InputManager.EnableNativeInput` is false, so InControl reads controllers through Unity's legacy joystick input. Its native mode (`InControlNative.bundle`, IOKit HID) was also tried with the Pro Controller: it can't read it either.

Check: `scripts/devtools.sh il InControl.InputManager::SetupInternal`

## InControl API the mod uses

| Member | Notes |
| --- | --- |
| `InputDevice(string name)` | Constructor. Sets `SortOrder` to `int.MaxValue`. |
| `InputDevice.AddControl(InputControlType, string)` | Declares a control. |
| `InputDevice.UpdateWithValue(...)`, `UpdateWithState(...)` | Protected. Report a control's value for the current tick. |
| `InputDevice.Update(ulong, float)` | Virtual, called every frame. |
| `InputDevice.Vibrate(float, float)` | Virtual; the game's rumble goes through it. |
| `InputDevice.DeviceClass`, `DeviceStyle`, `SortOrder`, `Meta` | Setters are protected. |
| `InputDevice.ControllerSymbology` | Added by the game's developers to InControl: which button icons to show for the device. |
| `InputDeviceManager` | Abstract: override `Update(ulong, float)` and `Destroy()`; protected `devices` list. |
| `InputManager.AddDeviceManager`, `AttachDevice`, `DetachDevice`, `Devices`, `ActiveDevice` | Public static. |

`InputManager.AttachDevice` sorts the device list by `SortOrder` with `List.Sort`, which is unstable: devices with equal values can change places. Values in use:

| Device | `SortOrder` |
| --- | --- |
| Unity joystick devices (`UnityInputDevice`) | 100 + joystick number |
| ProConMod devices | 500 + id |
| Native devices (`NativeInputDevice`) | 1000 + handle |
| Default | `int.MaxValue` |

Check: `scripts/devtools.sh members InControl.InputDevice`, `scripts/devtools.sh refs set_SortOrder`

## Control types

`InControl.InputControlType` values that matter here:

| Control | Value | Control | Value |
| --- | --- | --- | --- |
| `LeftStickUp` / `Down` / `Left` / `Right` | 1–4 | `Back` | 100 |
| `LeftStickButton` | 5 | `Start` | 101 |
| `RightStickUp` / `Down` / `Left` / `Right` | 6–9 | `Select` | 102 |
| `RightStickButton` | 10 | `Options` | 104 |
| `DPadUp` / `Down` / `Left` / `Right` | 11–14 | `Home` | 108 |
| `LeftTrigger` / `RightTrigger` | 15 / 16 | `Plus` / `Minus` | 112 / 113 |
| `LeftBumper` / `RightBumper` | 17 / 18 | `TouchPadButton` | 255 |
| `Action1`–`Action4` | 19–22 | `Button0`… (unknown controllers) | 500… |

Check: `scripts/devtools.sh enum InControl.InputControlType`

## Default bindings

The game's actions live in `GungeonActions`. Each player picks a controls preset (`GameOptions/ControlPreset`: `RECOMMENDED` = 0, `FLIPPED_TRIGGERS` = 1, `CUSTOM` = 2). Controller bindings of the two built-in presets:

| Action | Recommended | Flipped triggers |
| --- | --- | --- |
| Shoot | `RightBumper` | `RightTrigger` |
| Dodge roll | `LeftBumper`, `Action2` | `LeftTrigger`, `Action2` |
| Use item | `RightTrigger` | `RightBumper` |
| Map | `LeftTrigger` | `LeftBumper` |
| Interact | `Action1` | `Action1` |
| Reload | `Action3` | `Action3` |
| Gun quick equip | `Action4` | `Action4` |
| Cycle gun up / down | `DPadLeft` / `DPadRight` | same |
| Drop gun / drop item | `DPadDown` / `DPadUp` | same |
| Pause | `Start`, `Select`, `Options` | same |
| Equipment menu | `TouchPadButton`, `Back` | same |

Movement is on the left stick and aiming on the right stick. Blank has only a keyboard binding (`Q`) by default.

So a device has to report `Start` (or `Select`/`Options`) to pause and `Back` to open the equipment menu; `Plus` and `Minus` aren't bound to anything.

Check: `scripts/devtools.sh il GungeonActions::InitializeDefaults`, `scripts/devtools.sh il GungeonActions::InitializeSwappedTriggersPreset`

## Co-op: which device each player gets

`InControl.InputManager.GetActiveDeviceForPlayer(int playerID)` was added by the game's developers:

- With fewer than two players it returns `InputManager.ActiveDevice`, the device used most recently.
- Otherwise it looks up `GameManager.Options.PlayerIDtoDeviceIndexMap[playerID]` (adding `playerID → playerID` if missing) and returns `InputManager.Devices[index]`, or null if the index is out of range.

So in co-op, a player's controller is decided by its position in the device list, not by which controller they use. The map is public, and the game changes it in `BraveInput.ReassignPlayerPort` (the Controller Port option), `BraveInput.AssignPlayerTwoToNextActiveDevice` and `BraveInput.DoStartupAssignmentOfControllers`. `GameManager.Options` is a public static property, and `GameManager.HasInstance` tells whether the game manager exists yet.

Check: `scripts/devtools.sh il InControl.InputManager::GetActiveDeviceForPlayer`, `scripts/devtools.sh refs PlayerIDtoDeviceIndexMap`

## Button icons

`UIControllerButtonHelper.GetControllerButtonSpriteName(InputControlType control, GameOptions.ControllerSymbology symbology, GungeonActions actions)` picks the icon sprite for a control.

- `GameOptions/ControllerSymbology`: `PS4` = 0, `Xbox` = 1, `AutoDetect` = 2, `Switch` = 3. With `AutoDetect` the game uses the device's `ControllerSymbology`.
- Switch icons, as shipped: `Action1`–`Action4` → `switch_b`, `switch_a`, `switch_y`, `switch_x`, which are the Nintendo labels of the buttons in the Xbox positions. The patcher swaps them so the icon matches the printed letter.
- `Start` and `Options` → `switch_plus`; `Select` and `Pause` → `switch_minus`; `Back` → no icon. The patcher adds `switch_minus` for `Back`.
- The option is "Controller Button Images" (`#OPTIONS_BUTTONIMAGES`), stored per player as `m_playerOnePreferredSymbology` and `m_playerTwoPreferredSymbology`.

Check: `scripts/devtools.sh il UIControllerButtonHelper::GetControllerButtonSpriteName`, `scripts/devtools.sh enum GameOptions/ControllerSymbology`

## Rumble

`BraveInput.SetVibration(float, float)` calls `InputDevice.Vibrate(float, float)` on the player's device. InControl's own `Vibrate(float)` and `StopVibration()` end up in the same two-motor call.

Check: `scripts/devtools.sh refs InControl.InputDevice::Vibrate`

## Saved settings

`SlotA.options` is a `version: 0` line followed by JSON. Keys related to controls:

| Key | Contents |
| --- | --- |
| `m_currentControlPreset`, `m_currentControlPresetP2` | `RECOMMENDED`, `FLIPPED_TRIGGERS` or `CUSTOM` |
| `playerOneBindingDataV2`, `playerTwoBindingDataV2` | Custom bindings: base64 of InControl's binary `BIND` format, empty when the player never customized |
| `m_playerOnePreferredSymbology`, `m_playerTwoPreferredSymbology` | Button icon style |
| `allowXinputControllers`, `allowNonXinputControllers`, `allowUnknownControllers` | Which controller kinds the game accepts |

The `BIND` format is documented at the top of the `Bindings` class in `tools/DevTools/Program.cs`. One detail matters for this mod: a binding made while InControl saw a controller as unknown is stored as an "unknown device" binding (for example `Button7`). It never applies to a known device such as ProConMod's, so an action bound only that way doesn't respond.

Check: `scripts/devtools.sh bindings`
