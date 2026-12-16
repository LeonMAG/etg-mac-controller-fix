# Contributing

Thanks for helping Enter the Gungeon work with Nintendo controllers on the Mac. Contributions of every size are welcome, and you don't need to write code to make a useful one.

By taking part you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help

- **Tell us if it works on your setup.** The mod has been tested on one setup only: the Epic Games Store version, an Apple Silicon Mac and the Switch Pro Controller. Reports from Steam, Intel Macs, other macOS versions, Joy-Con or third-party controllers help a lot, whether it works or not. Use the **Compatibility report** issue form.
- **Report a bug.** Use the **Bug report** issue form and include the output of `scripts/diagnose.sh` (see below).
- **Improve the documentation.** Anything that confused you probably confuses others.
- **Write code.** Issues labeled [`good first issue`](https://github.com/LeonMAG/etg-mac-controller-fix/labels/good%20first%20issue) and [`help wanted`](https://github.com/LeonMAG/etg-mac-controller-fix/labels/help%20wanted) are good places to start. For anything larger than a small fix, open an issue first so we can agree on the approach.

## Ground rules

- **English only**, in code, comments, docs, commits, issues and pull requests.
- **Never commit game files**: no DLLs, bundles, game assets or decompiled game code. The game is copyrighted; this repository contains only our own source, and the installer patches each player's own copy.
- **The game must keep working if the mod fails.** Changes must not let an error in the mod break the game.

## Reporting a problem

Run this from the repository folder and paste its output into the issue:

```bash
scripts/diagnose.sh
```

It lists your macOS and Mac model, the game version and store, whether the mod is installed, which game controllers are paired, what the mod can read from them right now, your saved control bindings and the mod's lines from the game log. It changes nothing, and it shows paths in your home folder as `~` so your user name isn't included. Read it before posting if you want to check.

## Development setup

You need a Mac with:

- macOS 11.3 or later
- Xcode Command Line Tools: `xcode-select --install`
- .NET SDK 8 or later: `brew install dotnet`
- Enter the Gungeon, for the steps that compile against the game or patch it
- A Switch Pro Controller, for testing in the game

Then:

```bash
git clone https://github.com/LeonMAG/etg-mac-controller-fix.git
cd etg-mac-controller-fix
scripts/build.sh
```

`scripts/build.sh` builds every part into `build/` and never touches the game.

### Project layout

| Path | Contents |
| --- | --- |
| `src/ProConBridge/` | Native bridge (Objective-C) that reads controllers through Apple's GameController framework |
| `src/ProConMod/` | The mod (C#) that the game loads |
| `src/Patcher/` | The tool that patches the game's `Assembly-CSharp.dll` |
| `tools/` | Developer tools behind `scripts/devtools.sh` and `scripts/probe.sh` |
| `scripts/` | Build, check, test and diagnostic scripts |
| `docs/` | [Architecture](docs/ARCHITECTURE.md) and [game internals](docs/GAME-INTERNALS.md) |

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) before changing code: it explains how the parts fit together. [AGENTS.md](AGENTS.md) has a compact technical reference, including the contracts between the parts and the pitfalls already found.

### Useful scripts

| Script | What it does |
| --- | --- |
| `scripts/build.sh` | Builds everything into `build/` |
| `scripts/check.sh` | Builds with warnings as errors and checks that the parts agree with each other. Run it before every pull request. |
| `scripts/test-install.sh` | Tests install and uninstall end to end on a temporary copy of the game (about 15 seconds) |
| `scripts/probe.sh` | Shows what the bridge reads from your controllers, without the game. `--seconds 20` shows live input; `--lights` and `--rumble` test the player lights and rumble. |
| `scripts/devtools.sh` | Looks into the game's code and decodes its saved bindings. Run it without arguments for the list of commands. |
| `scripts/diagnose.sh` | The report for bug reports |

## Making a change

1. Fork the repository and create a branch from `main`.
2. Make your change. Keep it focused: one fix or feature per pull request.
3. Run the checks:
   ```bash
   scripts/check.sh
   scripts/test-install.sh   # if you changed install.sh, uninstall.sh, scripts/common.sh or the patcher
   ```
4. Test in the game. Install your build with `./install.sh`, then go through the checklist below for the parts you changed.
5. Add a line to `CHANGELOG.md` under `## [Unreleased]` if players will notice the change, and update `README.md` if it changes how to install, use or troubleshoot the mod.
6. Open a pull request and fill in the template.

### In-game checklist

- [ ] The controller is detected: `[ProConMod] Attached Switch Pro Controller #1` in `~/Library/Logs/Unity/Player.log`
- [ ] Menus: the D-pad and left stick move, A confirms, B goes back
- [ ] Moving and aiming with both sticks
- [ ] Shooting, dodge rolling, reloading, using an item, the map
- [ ] + pauses, − opens the equipment menu
- [ ] Button icons match the printed letters (Controller Button Images set to Switch, then Xbox)
- [ ] Rumble when you take damage
- [ ] Co-op with two controllers: each controls its own player, and the player lights show 1 and 2
- [ ] Turning a controller off and on again during play

### Coding style

Match the code around your change. In particular:

- **C# (ProConMod):** C# 7.3 on the game's Mono with the .NET 3.5 profile, so no `async`, tuples or newer APIs. Braces on their own line, 4 spaces. Catch exceptions at the boundary with the game and log them with the `[ProConMod]` prefix.
- **Objective-C (bridge):** ARC, 4 spaces. Exported functions are plain C with the `PCB_` prefix and `PCB_EXPORT`. The bridge is built for x86_64 only, because the game is.
- **C# (patcher, tools):** .NET 8.
- **Shell:** must run on macOS's bash 3.2. Use `set -euo pipefail` in scripts that change anything. Keep scripts clean under ShellCheck (`brew install shellcheck`). 2 spaces.
- **Comments** explain why, not what.

`.editorconfig` sets the basics for most editors.

### Commit messages

Write the subject in the imperative mood, in about 72 characters or fewer: "Fix rumble after a controller reconnects". Use the body to explain why the change is needed.

## Using AI tools

AI coding assistants are welcome here, and the repository is set up for them: [AGENTS.md](AGENTS.md) (also loaded through [CLAUDE.md](CLAUDE.md)) gives them the project's rules, commands and technical background.

If you use one:

- You're responsible for the contribution: read and understand every line before you submit it.
- Test it yourself in the game with a controller. An AI agent can build and run the checks, but it can't press buttons.
- Say so in the pull request template, and mention which parts it wrote.

## For maintainers: releasing

1. Move the `## [Unreleased]` entries in `CHANGELOG.md` under a new `## [x.y.z] - YYYY-MM-DD` heading, leaving an empty `## [Unreleased]` above it.
2. Set `ProConMod.Bootstrap.Version` in `src/ProConMod/ProConMod.cs` to the same version. `scripts/check.sh` fails if the two don't match.
3. Run `scripts/check.sh` and `scripts/test-install.sh`, and play-test with the in-game checklist.
4. Commit, tag `vx.y.z`, push the tag, and create a GitHub release with the changelog entries.

## License

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
