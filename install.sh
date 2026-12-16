#!/usr/bin/env bash
# Builds the mod from source and installs it into Enter the Gungeon.
# Usage: ./install.sh [/path/to/EtG_OSX.app]
set -euo pipefail

# shellcheck source=scripts/common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/scripts/common.sh"

find_game "${1:-}"
ensure_game_closed
require_xcode
require_dotnet

# 1. Native bridge.
info "Building ProConBridge.bundle"
build_bridge

# 2. Patcher.
info "Building the patcher"
build_patcher

# 3. Back up the original Assembly-CSharp.dll (or check the existing backup).
STATE="$("${PATCHER[@]}" status "$GAME_DLL")"
case "$STATE" in
  original)
    info "Backing up the original Assembly-CSharp.dll to Assembly-CSharp.dll.orig"
    cp -p "$GAME_DLL" "$BACKUP_DLL"
    ;;
  patched)
    [[ -f "$BACKUP_DLL" ]] || die "Assembly-CSharp.dll is already patched and there is no backup. Verify the game files in your launcher, then run this script again."
    [[ "$("${PATCHER[@]}" status "$BACKUP_DLL")" == original ]] || die "The backup Assembly-CSharp.dll.orig is not an original file. Verify the game files in your launcher, remove the .orig file and run this script again."
    info "Already patched: reinstalling from the backup"
    ;;
  *)
    die "This version of Enter the Gungeon is not supported (Assembly-CSharp.dll: $STATE). Nothing was changed."
    ;;
esac

# 4. ProConMod.dll, compiled against the original game assembly (the backup, checked in step 3).
info "Building ProConMod.dll"
build_mod "$BACKUP_DLL"

# 5. Patch a copy of the original, then move it into place in one step.
info "Patching Assembly-CSharp.dll"
"${PATCHER[@]}" patch "$BACKUP_DLL" "$MANAGED/.Assembly-CSharp.dll.new" >/dev/null
mv -f "$MANAGED/.Assembly-CSharp.dll.new" "$GAME_DLL"

# 6. Copy the mod files.
info "Installing ProConMod.dll and ProConBridge.bundle"
cp "$BUILD_DIR/ProConMod.dll" "$MANAGED/ProConMod.dll"
mkdir -p "$PLUGINS"
rm -rf "$PLUGINS/ProConBridge.bundle"
cp -R "$BUILD_DIR/ProConBridge.bundle" "$PLUGINS/ProConBridge.bundle"

info "Done (ProConMod $(mod_version)). Pair your controller in System Settings > Bluetooth and start the game."
