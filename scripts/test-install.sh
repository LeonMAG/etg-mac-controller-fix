#!/usr/bin/env bash
# End-to-end tests of install.sh and uninstall.sh on a throwaway copy of the game.
# The real game is only read (its DLLs are copied); nothing in it changes.
# Usage: scripts/test-install.sh [/path/to/EtG_OSX.app]
#
# Covers: fresh install, reinstall, reinstall after a game update, a game that is running,
# a broken backup, a patched game without backup, an unsupported game, a wrong path,
# uninstall, and uninstall twice. Takes about a minute.
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

find_game "${1:-}"
SOURCE_ORIGINAL="$(original_game_dll)" || die "The game is patched and has no original backup: verify the game files in your launcher first."
SOURCE_MANAGED="$MANAGED"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/etg-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

# Not named *.app, and it never contains an executable: macOS protects app bundles once
# something in them has run, and would then block the tests from changing the copy.
FAKE="$WORK/Enter the Gungeon/EtG_OSX-copy"
F_MANAGED="$FAKE/Contents/Resources/Data/Managed"
F_DLL="$F_MANAGED/Assembly-CSharp.dll"
F_ORIG="$F_MANAGED/Assembly-CSharp.dll.orig"
F_MOD="$F_MANAGED/ProConMod.dll"
F_BRIDGE="$FAKE/Contents/Plugins/ProConBridge.bundle/Contents/MacOS/ProConBridge"
LOG="$WORK/output.log"

info "Copying the game's DLLs to $WORK"
mkdir -p "$FAKE/Contents/Resources/Data" "$FAKE/Contents/Plugins"
cp -R "$SOURCE_MANAGED" "$F_MANAGED"
rm -f "$F_MOD" "$F_ORIG"
cp "$SOURCE_ORIGINAL" "$F_DLL"
cp "$SOURCE_ORIGINAL" "$WORK/original.dll"

hash_of() { if [[ -f "$1" ]]; then shasum -a 256 "$1" | cut -c1-16; else echo missing; fi; }
ORIGINAL_HASH="$(hash_of "$WORK/original.dll")"

PASSED=0
FAILED=0
check() {
  local description="$1"
  shift
  if "$@"; then
    PASSED=$((PASSED + 1)); printf '  ok    %s\n' "$description"
  else
    FAILED=$((FAILED + 1)); printf '  FAIL  %s\n' "$description"
    sed 's/^/        | /' "$LOG"
  fi
}
same() { [[ "$1" == "$2" ]]; }
succeeds() { "$@" >"$LOG" 2>&1; }
fails() { ! "$@" >"$LOG" 2>&1; }
fails_with() { local text="$1"; shift; ! "$@" >"$LOG" 2>&1 && grep -q -- "$text" "$LOG"; }
install() { "$REPO_ROOT/install.sh" "$FAKE"; }
uninstall() { "$REPO_ROOT/uninstall.sh" "$FAKE"; }

echo "1. Fresh install"
check "install.sh succeeds" succeeds install
check "Assembly-CSharp.dll is patched" is_patched "$F_DLL"
check "the backup is the original" same "$(hash_of "$F_ORIG")" "$ORIGINAL_HASH"
check "ProConMod.dll is installed" test -f "$F_MOD"
check "ProConBridge.bundle is installed" test -f "$F_BRIDGE"
check "the bridge is x86_64, like the game" eval 'lipo -archs "$F_BRIDGE" | grep -qx x86_64'
PATCHED_HASH="$(hash_of "$F_DLL")"
MOD_HASH="$(hash_of "$F_MOD")"

echo "2. Reinstall"
check "install.sh succeeds" succeeds install
check "it says it reinstalls from the backup" grep -q "reinstalling from the backup" "$LOG"
check "the patched file is identical (deterministic)" same "$(hash_of "$F_DLL")" "$PATCHED_HASH"
check "ProConMod.dll is identical (deterministic)" same "$(hash_of "$F_MOD")" "$MOD_HASH"
check "the backup is still the original" same "$(hash_of "$F_ORIG")" "$ORIGINAL_HASH"

echo "3. Reinstall after a game update (the launcher restored an original file, the old backup is stale)"
cp "$WORK/original.dll" "$F_DLL"
echo stale >"$F_ORIG"
check "install.sh succeeds" succeeds install
check "the backup is replaced with the current original" same "$(hash_of "$F_ORIG")" "$ORIGINAL_HASH"
check "the game is patched again" same "$(hash_of "$F_DLL")" "$PATCHED_HASH"

echo "4. The game is running"
# A stand-in "ps" that lists the copy's game executable as running; nothing is launched.
mkdir -p "$WORK/bin"
printf '#!/bin/sh\necho "%s"\n' "$FAKE/Contents/MacOS/EtG_OSX" >"$WORK/bin/ps"
chmod +x "$WORK/bin/ps"
check "install.sh refuses" fails_with "is running" env PATH="$WORK/bin:$PATH" "$REPO_ROOT/install.sh" "$FAKE"
check "uninstall.sh refuses" fails_with "is running" env PATH="$WORK/bin:$PATH" "$REPO_ROOT/uninstall.sh" "$FAKE"
check "nothing changed" same "$(hash_of "$F_DLL")" "$PATCHED_HASH"

echo "5. The backup is not an original file"
echo broken >"$F_ORIG"
check "install.sh refuses" fails_with "not an original file" install
check "nothing changed" same "$(hash_of "$F_DLL")" "$PATCHED_HASH"
cp "$WORK/original.dll" "$F_ORIG"

echo "6. Patched, without a backup"
mv "$F_ORIG" "$WORK/saved.orig"
check "install.sh refuses" fails_with "no backup" install
check "uninstall.sh refuses" fails_with "No backup found" uninstall
check "nothing changed" same "$(hash_of "$F_DLL")" "$PATCHED_HASH"
mv "$WORK/saved.orig" "$F_ORIG"

echo "7. Uninstall"
check "uninstall.sh succeeds" succeeds uninstall
check "the original Assembly-CSharp.dll is back" same "$(hash_of "$F_DLL")" "$ORIGINAL_HASH"
check "the backup is gone" test ! -e "$F_ORIG"
check "ProConMod.dll is gone" test ! -e "$F_MOD"
check "ProConBridge.bundle is gone" test ! -e "$FAKE/Contents/Plugins/ProConBridge.bundle"

echo "8. Uninstall again"
check "uninstall.sh succeeds" succeeds uninstall
check "the original Assembly-CSharp.dll is still there" same "$(hash_of "$F_DLL")" "$ORIGINAL_HASH"

echo "9. Unsupported game version"
cp "$F_MANAGED/UnityEngine.dll" "$F_DLL"
UNSUPPORTED_HASH="$(hash_of "$F_DLL")"
check "install.sh refuses" fails_with "not supported" install
check "nothing changed" same "$(hash_of "$F_DLL")" "$UNSUPPORTED_HASH"
check "no backup was made" test ! -e "$F_ORIG"
cp "$WORK/original.dll" "$F_DLL"

echo "10. Wrong path"
check "install.sh refuses" fails "$REPO_ROOT/install.sh" "$WORK/missing/EtG_OSX.app"
check "uninstall.sh refuses" fails "$REPO_ROOT/uninstall.sh" "$WORK/missing/EtG_OSX.app"

echo
if [[ "$FAILED" -eq 0 ]]; then
  info "All $PASSED checks passed."
else
  die "$FAILED of $((PASSED + FAILED)) checks failed."
fi
