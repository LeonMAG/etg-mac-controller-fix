# Changelog

All notable changes to this project are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [semantic versioning](https://semver.org/).

## [Unreleased]

## [1.1.1] - 2026-12-16

### Fixed

- Co-op: the controller order could still change when the game also listed a controller through Unity, because both used the same sort values. ProConMod's controllers now use their own range.

### Added

- Contributor documentation: `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue forms and a pull request template.
- Instructions for AI coding agents (`AGENTS.md`), and technical documentation in `docs/`.
- Scripts: `scripts/build.sh`, `scripts/check.sh`, `scripts/test-install.sh`, `scripts/probe.sh`, `scripts/diagnose.sh` and `scripts/devtools.sh`.
- Continuous integration on GitHub Actions: builds every part and runs ShellCheck.

### Changed

- The installer and the new scripts share their build steps in `scripts/common.sh`, and ProConMod now compiles with warnings as errors.

## [1.1.0] - 2026-12-16

### Fixed

- \+ now pauses the game and − opens the equipment menu. The game binds those actions to Start and Back, and the mod reported + and − as other buttons.
- Co-op: each controller keeps its player. The game assigns controllers by their position in a list whose order could change.

### Added

- Rumble, on the left and right side separately.
- Player lights on each controller show which player it controls.
- A − icon for the equipment menu with Switch button icons; the game showed none.

## [1.0.0] - 2026-12-16

### Added

- Switch Pro Controller support through Apple's GameController framework: both sticks and every button.
- Face buttons follow the letters printed on the controller, and the game's Switch button icons are swapped to match.
- `install.sh` and `uninstall.sh`, which keep a verified backup of the game's original `Assembly-CSharp.dll`.
