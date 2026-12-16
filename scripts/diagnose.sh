#!/usr/bin/env bash
# Prints a report to paste into a bug report: your Mac, the game, the mod, your controllers,
# your saved bindings and the mod's lines in the game log. Changes nothing.
# Paths in your home folder are shown as ~, and only game controllers are listed.
# Usage: scripts/diagnose.sh [/path/to/EtG_OSX.app] [--no-probe]
#   --no-probe  skip the live bridge test (it needs Xcode Command Line Tools)
set -uo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

PROBE=1
APP_ARG=""
for arg in "$@"; do
  case "$arg" in
    --no-probe) PROBE=0 ;;
    -h|--help) sed -n '2,7p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) APP_ARG="$arg" ;;
  esac
done

yes_no() { if "$@"; then echo yes; else echo no; fi; }

# Version string the installed ProConMod.dll logs at startup, e.g. "1.1.0".
installed_mod_version() {
  /usr/bin/perl -0777 -ne 'if (/\(\0v\0e\0r\0s\0i\0o\0n\0 \0((?:[0-9.]\0)+)\)/) { ($v = $1) =~ s/\0//g; print $v }' "$1" 2>/dev/null
}

report() {
  echo "### System"
  echo "- macOS: $(sw_vers -productVersion) ($(sw_vers -buildVersion))"
  echo "- Mac: $(sysctl -n machdep.cpu.brand_string 2>/dev/null)"
  if [[ "$(sysctl -n hw.optional.arm64 2>/dev/null)" == 1 ]]; then
    echo "- Apple Silicon, Rosetta installed: $(yes_no test -f /Library/Apple/usr/share/rosetta/rosetta)"
  fi
  echo "- Xcode Command Line Tools: $(xcode-select -p 2>/dev/null || echo 'not installed')"
  echo "- .NET SDK: $(dotnet --version 2>/dev/null || echo 'not installed')"
  echo "- This repository: ProConMod $(mod_version)$(git -C "$REPO_ROOT" rev-parse --short HEAD 2>/dev/null | sed 's/^/, commit /')"

  echo
  echo "### Game"
  if try_find_game "$APP_ARG"; then
    local store=other
    case "$GAME_APP" in
      */Epic\ Games/*) store="Epic Games Store" ;;
      */steamapps/*) store=Steam ;;
    esac
    echo "- Path: $GAME_APP ($store)"
    echo "- Version: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$GAME_APP/Contents/Info.plist" 2>/dev/null)"
    echo "- Running now: $(yes_no game_is_running)"
    echo "- Assembly-CSharp.dll patched: $(yes_no is_patched "$GAME_DLL")"
    echo "- Original backup (.orig): $(if [[ -f "$BACKUP_DLL" ]]; then is_patched "$BACKUP_DLL" && echo 'present, but PATCHED' || echo present; else echo missing; fi)"
    if [[ -f "$MANAGED/ProConMod.dll" ]]; then
      echo "- ProConMod.dll: installed, version $(installed_mod_version "$MANAGED/ProConMod.dll")"
    else
      echo "- ProConMod.dll: missing"
    fi
    echo "- ProConBridge.bundle: $(if [[ -f "$PLUGINS/ProConBridge.bundle/Contents/MacOS/ProConBridge" ]]; then echo installed; else echo missing; fi)"
  else
    echo "- Enter the Gungeon not found in the default locations. Run: scripts/diagnose.sh /path/to/EtG_OSX.app"
  fi

  echo
  echo "### Controllers"
  echo "Bluetooth game controllers paired with this Mac:"
  if command -v python3 >/dev/null; then
    system_profiler -json SPBluetoothDataType 2>/dev/null | python3 -I -c '
import json, sys
try:
    data = json.load(sys.stdin)
except Exception:
    print("- (could not read Bluetooth information)"); sys.exit()
found = False
for section in data.get("SPBluetoothDataType", []):
    for key, state in (("device_connected", "connected"), ("device_not_connected", "not connected")):
        for entry in section.get(key, []) or []:
            for name, props in entry.items():
                kind = str(props.get("device_minorType", ""))
                if "gamepad" in kind.lower() or "joystick" in kind.lower() or any(s in name for s in ("Pro Controller", "Joy-Con")):
                    found = True
                    print(f"- {name}: {state}")
if not found:
    print("- none")'
  else
    echo "- (python3 not available: skipped)"
  fi
  local usb
  usb="$(ioreg -p IOUSB -l -w0 2>/dev/null | grep -o '"USB Product Name" = "[^"]*"' | grep -iE 'Pro Controller|Joy-Con|Nintendo' | sed 's/.*= "\(.*\)"/- \1 (USB)/')"
  [[ -n "$usb" ]] && echo "$usb"

  if [[ "$PROBE" == 1 ]]; then
    echo
    echo "What the bridge reads right now (same as the game will):"
    if command -v xcrun >/dev/null; then
      local probe_args=()
      [[ -n "${GAME_APP:-}" && -d "${PLUGINS:-}/ProConBridge.bundle" ]] && probe_args=(--installed)
      echo '```'
      ETG_APP="${GAME_APP:-}" "$REPO_ROOT/scripts/probe.sh" ${probe_args[@]+"${probe_args[@]}"} 2>&1 | grep -v '^==>'
      echo '```'
    else
      echo "- (Xcode Command Line Tools not installed: skipped)"
    fi
  fi

  if [[ -n "${GAME_APP:-}" ]] && command -v dotnet >/dev/null && compgen -G "$GAME_SETTINGS_DIR/*.options" >/dev/null; then
    echo
    echo "### Saved control bindings"
    echo '```'
    ETG_APP="$GAME_APP" "$REPO_ROOT/scripts/devtools.sh" bindings 2>&1 | grep -v '^==>'
    echo '```'
  fi

  echo
  echo "### Game log"
  if [[ -f "$GAME_LOG" ]]; then
    echo "Last run: $(stat -f '%Sm' "$GAME_LOG")"
    echo '```'
    grep -E '\[ProConMod\]|ProConBridge|swapping active device' "$GAME_LOG" | tail -n 40
    grep -E -A3 'Exception' "$GAME_LOG" | grep -E -B1 -A3 'ProConMod|ProConBridge|InControl' | head -n 30
    echo '```'
  else
    echo "- No game log at $GAME_LOG. Start the game once first."
  fi
}

# Show home folder paths as ~ so the report doesn't include your user name.
report | /usr/bin/perl -pe 'BEGIN { $h = quotemeta($ENV{HOME}) } s/$h/~/g'
