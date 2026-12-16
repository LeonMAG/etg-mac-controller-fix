# Shared helpers for install.sh and uninstall.sh. Not meant to be run directly.

DEFAULT_GAME_APPS=(
  "/Users/Shared/Epic Games/EnterTheGungeon/EtG_OSX.app"
  "$HOME/Library/Application Support/Steam/steamapps/common/Enter the Gungeon/EtG_OSX.app"
)

info() { printf '==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# Sets GAME_APP, MANAGED, PLUGINS, GAME_DLL and BACKUP_DLL.
# Uses $1 (or $ETG_APP) if given, otherwise the first default location that exists.
find_game() {
  GAME_APP="${1:-${ETG_APP:-}}"
  if [[ -z "$GAME_APP" ]]; then
    for candidate in "${DEFAULT_GAME_APPS[@]}"; do
      if [[ -d "$candidate" ]]; then GAME_APP="$candidate"; break; fi
    done
  fi
  [[ -n "$GAME_APP" ]] || die "Enter the Gungeon not found. Pass the path to EtG_OSX.app as the first argument."
  GAME_APP="${GAME_APP%/}"
  MANAGED="$GAME_APP/Contents/Resources/Data/Managed"
  PLUGINS="$GAME_APP/Contents/Plugins"
  GAME_DLL="$MANAGED/Assembly-CSharp.dll"
  BACKUP_DLL="$MANAGED/Assembly-CSharp.dll.orig"
  [[ -f "$GAME_DLL" ]] || die "$GAME_DLL not found. Is $GAME_APP an Enter the Gungeon install?"
  info "Game: $GAME_APP"
}

ensure_game_closed() {
  # "comm" is the executable path only, so this never matches its own grep process.
  if ps -axo comm= | grep -F -q -- "$GAME_APP/Contents/MacOS/EtG_OSX"; then
    die "Enter the Gungeon is running. Quit it and run this script again."
  fi
}

# True if the given Assembly-CSharp.dll contains the ProConMod hook.
is_patched() {
  /usr/bin/perl -0777 -ne 'exit(index($_, "P\0r\0o\0C\0o\0n\0M\0o\0d\0.\0B\0o\0o\0t\0s\0t\0r\0a\0p\0") >= 0 ? 0 : 1)' "$1"
}
