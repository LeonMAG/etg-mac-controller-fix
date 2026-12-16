# AGENTS.md

Instructions for AI coding agents working on this repository (Claude Code, Codex, GitHub Copilot, Cursor, Gemini and others). Human contributors: start with [CONTRIBUTING.md](CONTRIBUTING.md); this file is also a dense technical summary that you may find useful.

## The project in brief

Enter the Gungeon on macOS can't read the Nintendo Switch Pro Controller. macOS's GameController framework claims the controller, and the game only reads raw HID devices. This mod adds the controller back:

1. `src/ProConBridge/ProConBridge.m` is a native x86_64 bundle. It reads Nintendo controllers through GameController, and drives their rumble and player lights.
2. `src/ProConMod/ProConMod.cs` is a C# assembly loaded into the game. It registers an InControl device manager that turns each controller into a regular InControl device.
3. `src/Patcher/Program.cs` is a Mono.Cecil tool. The installer runs it to make three small patches to the game's `Assembly-CSharp.dll`: the hook that loads ProConMod, and two button icon fixes.

Deeper explanations: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) (how the parts work together) and [docs/GAME-INTERNALS.md](docs/GAME-INTERNALS.md) (facts about the game's code that the mod depends on).

## Rules

These are not style preferences. Breaking one can harm users or the project.

1. **Everything in English:** code, comments, docs, commit messages, issue and pull request text.
2. **Never commit game files or build output.** No `.dll`, `.bundle`, game assets or decompiled game source. The game is copyrighted; this repository ships only its own source, and the installer patches the user's own copy. Short IL excerpts and member names are fine in docs and discussions when they explain something; large blocks of decompiled code are not. `scripts/check.sh` rejects tracked binaries.
3. **Don't change a real game install unless the user asks you to.** Then use only `./install.sh` and `./uninstall.sh`, which keep a verified backup. For tests, use `scripts/test-install.sh`, which works on a throwaway copy.
4. **Don't change the user's saved game settings** (`~/Library/Application Support/Dodge Roll/Enter the Gungeon/*.options`) unless asked, and back the file up first. To read them, use `scripts/devtools.sh bindings`, which is read-only.
5. **The game must keep working when the mod is missing or fails.** The hook loads ProConMod through reflection, so a missing DLL is skipped. ProConMod catches its own exceptions and disables itself when the native bridge can't load. Keep it that way: no exception may escape into the game's input loop.
6. **The patcher refuses what it doesn't recognize.** `Patcher status` must answer `unsupported` for any `Assembly-CSharp.dll` that doesn't match exactly what the patches expect. A wrong patch breaks the game; a refusal changes nothing.
7. **Verify before you finish.** Run `scripts/check.sh`. If you changed `install.sh`, `uninstall.sh`, `scripts/common.sh` or the patcher, also run `scripts/test-install.sh`. Both need macOS; `test-install.sh` also needs the game installed.
8. **You can't press controller buttons.** Behavior in the game needs a human with a controller. Say what you could and couldn't verify, ask the human to test, and fill in the testing section of the pull request template honestly. `scripts/probe.sh --seconds 20` shows live input while a human presses buttons, which lets you check a mapping change without the game.

## Repository map

| Path | What it is |
| --- | --- |
| `install.sh`, `uninstall.sh` | User-facing installer and uninstaller. Keep their output short and friendly. |
| `scripts/common.sh` | Shared helpers: finding the game, build steps, patch detection. Sourced by every script. |
| `scripts/build.sh` | Builds every part into `build/` without touching the game. |
| `scripts/check.sh` | Builds with warnings as errors and checks the contracts between the parts. CI runs it with `--no-game`. |
| `scripts/test-install.sh` | End-to-end tests of install and uninstall on a throwaway copy of the game (34 checks, about 15 s). |
| `scripts/probe.sh` | Loads the bridge like the game does and prints what it reads; tests lights and rumble. |
| `scripts/diagnose.sh` | Report for bug reports: system, game, mod, controllers, bindings, log. Changes nothing. |
| `scripts/devtools.sh` | Read-only tools to research the game's code and decode its saved bindings. |
| `src/ProConBridge/ProConBridge.m` | Native bridge (Objective-C, x86_64). Exports `PCB_*` C functions. |
| `src/ProConMod/ProConMod.cs` | The mod (C# 7.3, Mono .NET 3.5 profile). |
| `src/Patcher/` | The patcher (.NET 8, Mono.Cecil). |
| `tools/DevTools/` | The tool behind `scripts/devtools.sh` (.NET 8, Mono.Cecil). |
| `tools/BridgeProbe/BridgeProbe.m` | The tool behind `scripts/probe.sh` (Objective-C, x86_64). |
| `docs/` | Architecture and game internals. |
| `.github/` | Issue forms, pull request template, CI. |

`build/` is created by the scripts and ignored by git.

## Commands

All scripts run on macOS from any directory. Requirements: Xcode Command Line Tools and the .NET SDK 8 or newer. Most scripts find the game in its default Epic Games or Steam location; set `ETG_APP=/path/to/EtG_OSX.app` or pass the path to use another one.

| Goal | Command | Needs the game | Changes the game |
| --- | --- | --- | --- |
| Build everything | `scripts/build.sh` | Only for `ProConMod.dll` | No |
| Check before committing | `scripts/check.sh` | Optional (extra checks) | No |
| Same checks as CI | `scripts/check.sh --no-game` | No | No |
| Test install and uninstall | `scripts/test-install.sh` | Yes (read only) | No |
| Test the bridge with real controllers | `scripts/probe.sh [--seconds N] [--lights] [--rumble]` | No | No |
| Look into the game's code | `scripts/devtools.sh find\|members\|il\|refs\|enum ...` | Yes (read only) | No |
| Read saved bindings | `scripts/devtools.sh bindings` | Yes (read only) | No |
| Diagnostic report | `scripts/diagnose.sh` | Optional | No |
| Install, uninstall | `./install.sh`, `./uninstall.sh` | Yes | **Yes**: only when the user asks |

`scripts/check.sh` exits non-zero on any failure, and `scripts/test-install.sh` does the same on any failed check; both print `FAIL` lines explaining it. `scripts/probe.sh` exits 3 when no Nintendo controller is connected.

## Contracts between the parts

When you change one side, change the other in the same commit.

| Contract | Where | Enforced by |
| --- | --- | --- |
| Functions the bridge exports = functions ProConMod imports = functions BridgeProbe loads | `PCB_EXPORT` functions in `ProConBridge.m`, `[DllImport]` in `ProConMod.cs`, `dlsym` in `BridgeProbe.m` | `scripts/check.sh` |
| Floats per controller in the poll buffer | `PCB_STRIDE`, `ProConDeviceManager.Stride`, `STRIDE` | `scripts/check.sh` |
| What each buffer slot holds | Comment above `PCB_Poll`, `ProConDevice.Update`, `kButtons` in `BridgeProbe.m`, the table in `docs/ARCHITECTURE.md` | Review |
| Mod version | `ProConMod.Bootstrap.Version` and a `## [x.y.z]` heading in `CHANGELOG.md` | `scripts/check.sh` |
| Button mapping | `ProConDevice` controls, the glyph patches in the patcher, the button table in `README.md` | Review |
| The hook's type name `ProConMod.Bootstrap, ProConMod` | `HookTypeName` in the patcher, `is_patched` in `common.sh`, the class in `ProConMod.cs` | `scripts/test-install.sh` |
| The startup log line `... (version x.y.z).` | `Bootstrap.Init` in `ProConMod.cs`, `installed_mod_version` in `diagnose.sh` | Review |

## Technical constraints

- **The game is x86_64 only** (Unity 2017.4.27f1). On Apple Silicon it runs under Rosetta, so the bridge and BridgeProbe must be x86_64 too. Never build them arm64 or universal.
- **ProConMod runs on the game's Mono, .NET 3.5 profile.** It's compiled with C# 7.3 against the game's own `mscorlib`, with `-nostdlib` (see `build_mod` in `scripts/common.sh`). Not available: `Task`/`async`, `ValueTuple` (so no tuple syntax), `Span`, anything newer than .NET 3.5. LINQ (`System.Core`) and string interpolation are fine.
- **InControl 1.6.17 lives inside `Assembly-CSharp.dll`** (namespace `InControl`), not in a separate DLL. ProConMod references `Assembly-CSharp.dll` to use it.
- **The patcher must import framework types from the game's corlib**, not from the .NET 8 runtime it runs on. Use `module.TypeSystem.Object.Resolve().Module` as the existing code does; otherwise the patched DLL references assemblies that don't exist in the game.
- **Shell scripts must run on macOS's bash 3.2:** no associative arrays, `mapfile` or `${var,,}`. Expand possibly empty arrays as `${a[@]+"${a[@]}"}` under `set -u`. Use `set -euo pipefail` in scripts that change anything. Keep them ShellCheck-clean (CI runs ShellCheck).
- **Minimum macOS is 11.3**, the first version with the GameController APIs the bridge needs.

## Researching the game's code

Use `scripts/devtools.sh` instead of a decompiler. It reads the installed game's original `Assembly-CSharp.dll` and never writes. Type names are full names; nested types use `/`.

```bash
scripts/devtools.sh find Vibrat                                    # names containing "Vibrat"
scripts/devtools.sh members InControl.InputDevice                  # fields, properties, methods
scripts/devtools.sh il InControl.InputManager::AttachDevice        # IL of a method
scripts/devtools.sh refs PlayerIDtoDeviceIndexMap                  # who uses a member
scripts/devtools.sh enum InControl.InputControlType                # enum values
scripts/devtools.sh enum GameOptions/ControllerSymbology
scripts/devtools.sh bindings                                       # saved control bindings
```

Facts already established, with how they were found, are in [docs/GAME-INTERNALS.md](docs/GAME-INTERNALS.md). Add to it when you establish a new one.

Runtime information is in the game's log, `~/Library/Logs/Unity/Player.log`. The mod prefixes its lines with `[ProConMod]`. Log anything new with that prefix too.

## Lessons already learned

Don't repeat these investigations.

- **Raw HID can't work.** Once GameController claims the Pro Controller, the HID device exposes only opaque vendor reports. Turning on InControl's native input (IOKit) was tried and fails the same way. Reading the controller through GameController is the only route.
- **Face buttons:** GameController reports them by position, Xbox style (its `buttonA` is the bottom button). ProConMod maps them by the letter printed on the Nintendo controller, and the patcher swaps the game's Switch icons to match.
- **The game binds Pause to Start, Select or Options, and the equipment menu to Back or TouchPadButton.** A device that reports `Plus` and `Minus` can't pause. Report game-facing buttons with the `InputControlType` values the game binds.
- **Co-op gives player N the device at a fixed index** of `InputManager.Devices`. `AttachDevice` sorts that list by `SortOrder` with an unstable sort, so every device needs a distinct `SortOrder`.
- **Bindings saved while a controller was "unknown"** are stored as unknown-device bindings and don't apply once the controller is known. `scripts/devtools.sh bindings` flags them.
- **Don't run an executable inside an `.app` bundle in tests.** macOS then protects the bundle (App Management): changing it shows a permission prompt and fails. `scripts/test-install.sh` uses a copy that isn't named `.app` and a stand-in `ps` to simulate a running game.
- **Replace the game's DLL in one step** (write to a temp file in the same folder, then `mv`), and refuse to run while the game is running.
- **The installer compiles ProConMod against the backup only after verifying it**, so a launcher update with a stale backup can't produce a mismatched build.
- **Detect the running game with `ps -axo comm=`**, which shows only executable paths, so the check never matches its own `grep`.

## Commits and pull requests

- Branch from `main`. Keep each pull request to one change.
- Commit subject in the imperative mood, up to about 72 characters ("Fix rumble after reconnect"); a body that explains why.
- User-visible changes go in `CHANGELOG.md` under `## [Unreleased]`, and in `README.md` when they change how to install, use or troubleshoot the mod.
- Fill in the pull request template, including what you tested and how. Mark the pull request as AI-assisted there; follow your tool's convention for a `Co-authored-by` trailer.
- Don't bump `Bootstrap.Version`; maintainers do that when they release.
