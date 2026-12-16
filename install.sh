#!/usr/bin/env bash
# Builds the mod from source and installs it into Enter the Gungeon.
# Usage: ./install.sh [/path/to/EtG_OSX.app]
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD="$ROOT/build"
source "$ROOT/scripts/common.sh"

find_game "${1:-}"
ensure_game_closed

command -v xcrun >/dev/null || die "Xcode Command Line Tools are required: xcode-select --install"
command -v dotnet >/dev/null || die ".NET SDK 8 or newer is required: brew install dotnet (or https://dot.net)"

rm -rf "$BUILD"
mkdir -p "$BUILD/ProConBridge.bundle/Contents/MacOS"

# 1. Native bridge. The game is an Intel (x86_64) app, so the bridge must be x86_64 too;
#    on Apple Silicon both run under Rosetta.
info "Building ProConBridge.bundle"
xcrun clang -arch x86_64 -mmacosx-version-min=11.3 -fobjc-arc -O2 -bundle \
  -framework Foundation -framework GameController -framework CoreHaptics \
  "$ROOT/src/ProConBridge/ProConBridge.m" \
  -o "$BUILD/ProConBridge.bundle/Contents/MacOS/ProConBridge"

# 2. Patcher.
info "Building the patcher"
dotnet build "$ROOT/src/Patcher/Patcher.csproj" -c Release -o "$BUILD/patcher" --nologo -v quiet >/dev/null \
  || die "Patcher build failed. Run: dotnet build \"$ROOT/src/Patcher/Patcher.csproj\" to see the errors."
PATCHER=(dotnet "$BUILD/patcher/Patcher.dll")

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

# 4. ProConMod.dll, compiled against the game's own Mono assemblies with the C# compiler
#    that ships with the .NET SDK.
info "Building ProConMod.dll"
SDK_LINE="$(dotnet --list-sdks | tail -n 1)"
SDK_VERSION="${SDK_LINE%% *}"
SDK_DIR="${SDK_LINE#*[}"; SDK_DIR="${SDK_DIR%]}"
CSC="$SDK_DIR/$SDK_VERSION/Roslyn/bincore/csc.dll"
[[ -f "$CSC" ]] || die "C# compiler not found at $CSC"
REFS=()
for ref in mscorlib System System.Core UnityEngine UnityEngine.CoreModule Assembly-CSharp-firstpass; do
  REFS+=("-r:$MANAGED/$ref.dll")
done
# Compile against the original game assembly (the backup, checked in step 3).
REFS+=("-r:$BACKUP_DLL")
dotnet "$CSC" -nologo -noconfig -nostdlib -deterministic -optimize -langversion:7.3 -target:library \
  -out:"$BUILD/ProConMod.dll" "${REFS[@]}" "$ROOT/src/ProConMod/ProConMod.cs"

# 5. Patch a copy of the original.
info "Patching Assembly-CSharp.dll"
"${PATCHER[@]}" patch "$BACKUP_DLL" "$MANAGED/.Assembly-CSharp.dll.new" >/dev/null
mv -f "$MANAGED/.Assembly-CSharp.dll.new" "$GAME_DLL"

# 6. Copy the mod files.
info "Installing ProConMod.dll and ProConBridge.bundle"
cp "$BUILD/ProConMod.dll" "$MANAGED/ProConMod.dll"
mkdir -p "$PLUGINS"
rm -rf "$PLUGINS/ProConBridge.bundle"
cp -R "$BUILD/ProConBridge.bundle" "$PLUGINS/ProConBridge.bundle"

info "Done. Pair your controller in System Settings > Bluetooth and start the game."
