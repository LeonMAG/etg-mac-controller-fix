#!/usr/bin/env bash
# Removes the mod and restores the original Assembly-CSharp.dll.
# Usage: ./uninstall.sh [/path/to/EtG_OSX.app]
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/common.sh"

find_game "${1:-}"
ensure_game_closed

if is_patched "$GAME_DLL"; then
  [[ -f "$BACKUP_DLL" ]] || die "No backup found. Verify the game files in your launcher to restore Assembly-CSharp.dll."
  is_patched "$BACKUP_DLL" && die "The backup Assembly-CSharp.dll.orig is patched too. Verify the game files in your launcher instead."
  info "Restoring the original Assembly-CSharp.dll"
  mv -f "$BACKUP_DLL" "$GAME_DLL"
else
  # The game was updated or verified since the install: its current file is already original.
  info "Assembly-CSharp.dll is already original"
  rm -f "$BACKUP_DLL"
fi

info "Removing ProConMod.dll and ProConBridge.bundle"
rm -f "$MANAGED/ProConMod.dll"
rm -rf "$PLUGINS/ProConBridge.bundle"

info "Done. The game is back to its original state."
