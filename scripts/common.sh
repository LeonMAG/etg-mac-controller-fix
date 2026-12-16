# Shared helpers for install.sh, uninstall.sh and the scripts in scripts/.
# Source it; don't run it directly.
# Several variables set here (PLUGINS, PATCHER, DEVTOOLS...) are used by those scripts.
# shellcheck disable=SC2034

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="${ETG_BUILD_DIR:-$REPO_ROOT/build}"

# Where the game keeps its settings (SlotA.options...) and its Unity log.
GAME_SETTINGS_DIR="$HOME/Library/Application Support/Dodge Roll/Enter the Gungeon"
GAME_LOG="$HOME/Library/Logs/Unity/Player.log"

DEFAULT_GAME_APPS=(
  "/Users/Shared/Epic Games/EnterTheGungeon/EtG_OSX.app"
  "$HOME/Library/Application Support/Steam/steamapps/common/Enter the Gungeon/EtG_OSX.app"
)

info() { printf '==> %s\n' "$*"; }
warn() { printf 'warning: %s\n' "$*" >&2; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

# ---------------------------------------------------------------------------
# Game location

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

# Like find_game, but returns 1 instead of exiting when no game is found.
try_find_game() {
  local app="${1:-${ETG_APP:-}}" candidate
  if [[ -z "$app" ]]; then
    for candidate in "${DEFAULT_GAME_APPS[@]}"; do
      if [[ -f "$candidate/Contents/Resources/Data/Managed/Assembly-CSharp.dll" ]]; then app="$candidate"; break; fi
    done
  fi
  [[ -n "$app" && -f "${app%/}/Contents/Resources/Data/Managed/Assembly-CSharp.dll" ]] || return 1
  find_game "$app" >/dev/null
}

game_is_running() {
  # "comm" is the executable path only, so this never matches its own grep process.
  ps -axo comm= | grep -F -q -- "$GAME_APP/Contents/MacOS/EtG_OSX"
}

ensure_game_closed() {
  if game_is_running; then
    die "Enter the Gungeon is running. Quit it and run this script again."
  fi
}

# True if the given Assembly-CSharp.dll contains the ProConMod hook.
is_patched() {
  /usr/bin/perl -0777 -ne 'exit(index($_, "P\0r\0o\0C\0o\0n\0M\0o\0d\0.\0B\0o\0o\0t\0s\0t\0r\0a\0p\0") >= 0 ? 0 : 1)' "$1"
}

# The unmodified Assembly-CSharp.dll of the current game: the backup if the game is patched.
original_game_dll() {
  if is_patched "$GAME_DLL"; then
    [[ -f "$BACKUP_DLL" ]] && ! is_patched "$BACKUP_DLL" || return 1
    printf '%s\n' "$BACKUP_DLL"
  else
    printf '%s\n' "$GAME_DLL"
  fi
}

# ---------------------------------------------------------------------------
# Build steps. Every output goes to $BUILD_DIR; nothing here touches the game.

require_xcode() {
  command -v xcrun >/dev/null || die "Xcode Command Line Tools are required: xcode-select --install"
}

require_dotnet() {
  command -v dotnet >/dev/null || die ".NET SDK 8 or newer is required: brew install dotnet (or https://dot.net)"
}

mod_version() {
  sed -n 's/.*public const string Version = "\([^"]*\)".*/\1/p' "$REPO_ROOT/src/ProConMod/ProConMod.cs"
}

# Builds $BUILD_DIR/ProConBridge.bundle. Extra arguments go to clang (e.g. -Werror).
# The game is an Intel (x86_64) app, so the bridge must be x86_64 too; on Apple Silicon
# both run under Rosetta.
build_bridge() {
  require_xcode
  local bundle="$BUILD_DIR/ProConBridge.bundle"
  rm -rf "$bundle"
  mkdir -p "$bundle/Contents/MacOS"
  xcrun clang -arch x86_64 -mmacosx-version-min=11.3 -fobjc-arc -O2 -Wall "$@" -bundle \
    -framework Foundation -framework GameController -framework CoreHaptics \
    "$REPO_ROOT/src/ProConBridge/ProConBridge.m" \
    -o "$bundle/Contents/MacOS/ProConBridge"
}

# Builds a .NET project into $BUILD_DIR/<name>. Usage: build_dotnet_project <csproj> <name> [extra dotnet args]
build_dotnet_project() {
  require_dotnet
  local project="$1" name="$2"
  shift 2
  dotnet build "$project" -c Release -o "$BUILD_DIR/$name" --nologo -v quiet "$@" >"$BUILD_DIR/$name.log" 2>&1 || {
    cat "$BUILD_DIR/$name.log" >&2
    die "Build of $project failed."
  }
}

# Builds the patcher and sets PATCHER to the command that runs it.
build_patcher() {
  mkdir -p "$BUILD_DIR"
  build_dotnet_project "$REPO_ROOT/src/Patcher/Patcher.csproj" patcher "$@"
  PATCHER=(dotnet "$BUILD_DIR/patcher/Patcher.dll")
}

# Finds the C# compiler (Roslyn) that ships with the newest installed .NET SDK; sets CSC.
find_csc() {
  require_dotnet
  local sdk_line sdk_version sdk_dir
  sdk_line="$(dotnet --list-sdks | tail -n 1)"
  sdk_version="${sdk_line%% *}"
  sdk_dir="${sdk_line#*[}"; sdk_dir="${sdk_dir%]}"
  CSC="$sdk_dir/$sdk_version/Roslyn/bincore/csc.dll"
  [[ -f "$CSC" ]] || die "C# compiler not found at $CSC"
}

# Compiles $BUILD_DIR/ProConMod.dll against the game's own Mono assemblies (in $MANAGED)
# and the given unmodified Assembly-CSharp.dll. The game runs Mono's .NET 3.5 profile,
# so this compiles with -nostdlib against the game's mscorlib and C# 7.3.
build_mod() {
  local game_dll="$1" ref refs=()
  find_csc
  mkdir -p "$BUILD_DIR"
  for ref in mscorlib System System.Core UnityEngine UnityEngine.CoreModule Assembly-CSharp-firstpass; do
    refs+=("-r:$MANAGED/$ref.dll")
  done
  refs+=("-r:$game_dll")
  dotnet "$CSC" -nologo -noconfig -nostdlib -deterministic -optimize -langversion:7.3 -target:library \
    -warnaserror+ -out:"$BUILD_DIR/ProConMod.dll" "${refs[@]}" "$REPO_ROOT/src/ProConMod/ProConMod.cs"
}

# Builds the read-only developer tools and sets DEVTOOLS to the command that runs them.
build_devtools() {
  mkdir -p "$BUILD_DIR"
  build_dotnet_project "$REPO_ROOT/tools/DevTools/DevTools.csproj" devtools "$@"
  DEVTOOLS=(dotnet "$BUILD_DIR/devtools/DevTools.dll")
}

# Builds $BUILD_DIR/BridgeProbe, an x86_64 tool that loads the bridge like the game does.
build_probe() {
  require_xcode
  mkdir -p "$BUILD_DIR"
  xcrun clang -arch x86_64 -mmacosx-version-min=11.3 -fobjc-arc -O2 -Wall "$@" \
    -framework Foundation -framework AppKit \
    "$REPO_ROOT/tools/BridgeProbe/BridgeProbe.m" -o "$BUILD_DIR/BridgeProbe"
}

# True if $1 is missing or older than any source file under the directories that follow.
stale() {
  local output="$1"
  shift
  [[ ! -e "$output" ]] && return 0
  [[ -n "$(find "$@" -type f -not -path '*/obj/*' -not -path '*/bin/*' -newer "$output" -print -quit)" ]]
}
