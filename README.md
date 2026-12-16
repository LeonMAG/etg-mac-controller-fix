# etg-mac-controller-fix

Nintendo Switch Pro Controller support for **Enter the Gungeon on macOS**.

On a modern Mac, the game sees the Switch Pro Controller but doesn't respond to any of its buttons or sticks. This mod fixes that: the controller works with both analog sticks and every button. The button letters also match what the game shows on screen.

## Why the controller doesn't work

Enter the Gungeon for Mac is built with Unity 2017 and the InControl 1.6 input library. Both read controllers as raw HID devices.

Since macOS 11, Apple's GameController framework takes over the Switch Pro Controller and switches it into a proprietary report mode. To every other app, the controller then exposes only opaque vendor reports, with no buttons or axes that a HID reader can find. The game lists a `" Pro Controller"` joystick, but there is nothing in it it can read. Turning on InControl's own native input mode doesn't help, because that mode reads raw HID too.

Only apps that use Apple's GameController framework can read the controller now. Enter the Gungeon predates it.

## How the fix works

The mod has three parts:

| Part | What it does |
| --- | --- |
| `ProConBridge.bundle` | A small native plugin (Objective-C, x86_64) that reads Nintendo controllers through Apple's GameController framework. |
| `ProConMod.dll` | A C# assembly that registers an InControl device manager. It turns each Nintendo controller into a regular, known InControl controller with Switch button styling. |
| Patched `Assembly-CSharp.dll` | Two small changes to the game's own code (see below), made by the installer on your copy of the game. |

The patcher makes two changes to `Assembly-CSharp.dll`:

1. `InControl.InputManager.SetupInternal()` loads `ProConMod` at startup. It does this through reflection, so the game still starts normally if `ProConMod.dll` is missing.
2. The game's Nintendo Switch button icons are swapped to follow the letters printed on the controller.

Other controllers, the keyboard and the mouse are not affected. The mod ignores every controller that isn't made by Nintendo.

**This repository contains no game files.** The installer builds the mod from source and patches the copy of the game installed on your Mac. It keeps a backup of the original file next to it, as `Assembly-CSharp.dll.orig`.

## Requirements

- macOS 11.3 or later. Apple Silicon or Intel; on Apple Silicon the game runs under Rosetta, and so does the mod.
- Enter the Gungeon installed. The installer looks in these locations:
  - Epic Games Store: `/Users/Shared/Epic Games/EnterTheGungeon/EtG_OSX.app`
  - Steam: `~/Library/Application Support/Steam/steamapps/common/Enter the Gungeon/EtG_OSX.app`
- Xcode Command Line Tools: `xcode-select --install`
- .NET SDK 8 or later: `brew install dotnet`, or download it from [dot.net](https://dot.net).

## Install

1. Quit Enter the Gungeon.
2. Run:

```bash
git clone https://github.com/LeonMAG/etg-mac-controller-fix.git
cd etg-mac-controller-fix
./install.sh
```

If the game is installed somewhere else, pass the path to `EtG_OSX.app`:

```bash
./install.sh "/path/to/EtG_OSX.app"
```

Then pair the controller in **System Settings → Bluetooth** and start the game.

### After a game update

When the launcher updates the game, or you choose **Verify**, it replaces `Assembly-CSharp.dll` and the mod stops loading. Run `./install.sh` again. The installer notices that the file is original again and refreshes its backup before patching.

## Uninstall

```bash
./uninstall.sh
```

The uninstaller restores the original `Assembly-CSharp.dll` and removes `ProConMod.dll` and `ProConBridge.bundle`. You can also use your launcher's **Verify** option to restore the game files.

## Button mapping

Buttons follow the letters printed on the Nintendo controller.

| Pro Controller | Game control |
| --- | --- |
| A | A (Action 1) |
| B | B (Action 2) |
| X | X (Action 3) |
| Y | Y (Action 4) |
| L / R | Left / right bumper |
| ZL / ZR | Left / right trigger |
| + / − | Start / back |
| Left / right stick, stick clicks, D-pad | Same |

The on-screen letters match whether the game shows Xbox or Switch button icons. You choose the style with the **Controller Button Images** option in the game's options.

## Troubleshooting

The mod writes `[ProConMod]` lines to the game log. To see them, run:

```bash
grep ProConMod ~/Library/Logs/Unity/Player.log
```

A working setup shows lines like these:

```
[ProConMod] Native bridge loaded.
[ProConMod] Device manager registered.
[ProConMod] Attached Switch Pro Controller #1
[ProConMod] GameController sees 1 controller(s): [Pro Controller | Switch Pro Controller | ext=1]
```

- **No `[ProConMod]` lines at all:** the patch is not active. Usually the launcher has updated or verified the game. Run `./install.sh` again.
- **"GameController sees 0 controller(s)":** the controller isn't connected. Check that it appears as connected in System Settings → Bluetooth.

## Tested with

- Enter the Gungeon 2.1.9 (Epic Games Store), macOS 26.3, Apple M1 Pro, Switch Pro Controller over Bluetooth.

Untested so far: the Steam version, Joy-Con, and Intel Macs. Reports are welcome.

## Disclaimer

This is an unofficial fan-made fix. It is not affiliated with or endorsed by Dodge Roll or Devolver Digital. Use it at your own risk. The installer keeps a backup of the file it modifies, and the uninstaller restores it.

## License

[MIT](LICENSE)
