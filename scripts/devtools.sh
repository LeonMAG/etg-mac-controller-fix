#!/usr/bin/env bash
# Read-only tools to look into the game's code and saved settings. Changes nothing.
# Usage: scripts/devtools.sh <command> [args...]
#
#   find <text>               types and members whose name contains <text>
#   members <Type>...         fields (with constant values), properties and methods
#   il <Type>[::Method]...    IL of methods
#   refs <text>               methods whose IL mentions <text> (a member name or a string)
#   enum <Type>               values of an enum
#   bindings [file.options]   the control bindings the game saved (default: all its .options files)
#
# Works on the installed game's original Assembly-CSharp.dll (its backup when the mod is
# installed). Set ETG_APP=/path/to/EtG_OSX.app to use another install.
# Example: scripts/devtools.sh il InControl.InputManager::GetActiveDeviceForPlayer
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

if [[ $# -lt 1 || "$1" == -h || "$1" == --help ]]; then
  sed -n '2,15p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 2
fi

find_game "" >&2
DLL="$(original_game_dll)" || die "Assembly-CSharp.dll is patched and has no original backup. Verify the game files in your launcher."

if stale "$BUILD_DIR/devtools/DevTools.dll" "$REPO_ROOT/tools/DevTools"; then
  info "Building the developer tools" >&2
  build_devtools
fi

COMMAND="$1"
shift
if [[ "$COMMAND" == bindings && $# -eq 0 ]]; then
  shopt -s nullglob
  set -- "$GAME_SETTINGS_DIR"/*.options
  [[ $# -gt 0 ]] || die "No saved options in $GAME_SETTINGS_DIR. Start the game once first."
fi

exec dotnet "$BUILD_DIR/devtools/DevTools.dll" "$COMMAND" "$DLL" "$@"
