#!/usr/bin/env bash
# Builds every part of the mod into build/ without touching the game.
# Usage: scripts/build.sh [/path/to/EtG_OSX.app]
#
#   build/ProConBridge.bundle  native bridge
#   build/patcher/             patcher (Patcher.dll)
#   build/devtools/            read-only developer tools (DevTools.dll)
#   build/BridgeProbe          bridge test tool
#   build/ProConMod.dll        only when a game install is found: it compiles against the game's DLLs
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

info "Building ProConBridge.bundle"
build_bridge
info "Building BridgeProbe"
build_probe
info "Building the patcher"
build_patcher
info "Building the developer tools"
build_devtools

if try_find_game "${1:-}"; then
  if ORIGINAL="$(original_game_dll)"; then
    info "Building ProConMod.dll against $GAME_APP"
    build_mod "$ORIGINAL"
  else
    warn "The game's Assembly-CSharp.dll is patched and has no original backup: skipping ProConMod.dll."
  fi
else
  warn "Enter the Gungeon not found: skipping ProConMod.dll, which compiles against the game's DLLs."
fi

info "Done: $BUILD_DIR"
