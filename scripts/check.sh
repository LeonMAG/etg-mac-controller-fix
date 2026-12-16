#!/usr/bin/env bash
# Checks that run without a controller: builds every part with warnings as errors and
# checks the contracts between the parts. CI runs it with --no-game.
# With a game installed, it also compiles ProConMod.dll against the game and checks that
# the patcher supports that game version (on a copy; the game is not changed).
# Usage: scripts/check.sh [--no-game] [/path/to/EtG_OSX.app]
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

USE_GAME=1
APP_ARG=""
for arg in "$@"; do
  case "$arg" in
    --no-game) USE_GAME=0 ;;
    *) APP_ARG="$arg" ;;
  esac
done

FAILED=0
ok() { printf 'ok    %s\n' "$*"; }
fail() { printf 'FAIL  %s\n' "$*"; FAILED=$((FAILED + 1)); }
skip() { printf 'skip  %s\n' "$*"; }

cd "$REPO_ROOT"
MOD_SRC=src/ProConMod/ProConMod.cs
BRIDGE_SRC=src/ProConBridge/ProConBridge.m
PROBE_SRC=tools/BridgeProbe/BridgeProbe.m
SCRIPTS=(install.sh uninstall.sh scripts/*.sh)

# --- Shell scripts --------------------------------------------------------------------
syntax_ok=1
for script in "${SCRIPTS[@]}"; do bash -n "$script" || syntax_ok=0; done
if [[ "$syntax_ok" == 1 ]]; then ok "shell scripts parse"; else fail "shell script syntax errors"; fi
for script in "${SCRIPTS[@]}"; do
  [[ -x "$script" ]] || fail "$script is not executable (git update-index --chmod=+x $script)"
done
if command -v shellcheck >/dev/null; then
  if shellcheck -x --severity=warning "${SCRIPTS[@]}"; then ok "shellcheck"; else fail "shellcheck"; fi
else
  skip "shellcheck (not installed: brew install shellcheck)"
fi

# --- Builds -----------------------------------------------------------------------------
if (build_bridge -Werror); then ok "ProConBridge.bundle builds"; else fail "ProConBridge.bundle build"; fi
if (build_probe -Werror); then ok "BridgeProbe builds"; else fail "BridgeProbe build"; fi
if (build_patcher -p:TreatWarningsAsErrors=true); then ok "patcher builds"; else fail "patcher build"; fi
if (build_devtools -p:TreatWarningsAsErrors=true); then ok "developer tools build"; else fail "developer tools build"; fi

# --- Contracts between the parts --------------------------------------------------------
# Every function ProConMod imports must be exported by the bridge, and the reverse.
exports="$(nm -gU "$BUILD_DIR/ProConBridge.bundle/Contents/MacOS/ProConBridge" 2>/dev/null | awk '$3 ~ /^_PCB_/ { sub(/^_/, "", $3); print $3 }' | sort)"
imports="$(sed -n 's/.*static extern [a-z]* \(PCB_[A-Za-z]*\)(.*/\1/p' "$MOD_SRC" | sort)"
probe_uses="$(grep -o '"PCB_[A-Za-z]*"' "$PROBE_SRC" | tr -d '"' | sort -u)"
if [[ -n "$exports" && "$exports" == "$imports" ]]; then
  ok "bridge exports match ProConMod's imports ($(echo "$exports" | tr '\n' ' '))"
else
  fail "bridge exports [$(echo "$exports" | tr '\n' ' ')] differ from ProConMod's imports [$(echo "$imports" | tr '\n' ' ')]"
fi
if [[ "$probe_uses" == "$exports" ]]; then ok "BridgeProbe uses every bridge export"; else fail "BridgeProbe uses [$(echo "$probe_uses" | tr '\n' ' ')], the bridge exports [$(echo "$exports" | tr '\n' ' ')]"; fi

# The per-controller buffer layout must have the same size everywhere.
stride_bridge="$(sed -n 's/^#define PCB_STRIDE \([0-9]*\).*/\1/p' "$BRIDGE_SRC")"
stride_mod="$(sed -n 's/.*public const int Stride = \([0-9]*\);.*/\1/p' "$MOD_SRC")"
stride_probe="$(sed -n 's/^#define STRIDE \([0-9]*\).*/\1/p' "$PROBE_SRC")"
if [[ -n "$stride_bridge" && "$stride_bridge" == "$stride_mod" && "$stride_bridge" == "$stride_probe" ]]; then
  ok "buffer stride is $stride_bridge everywhere"
else
  fail "buffer stride differs: bridge=$stride_bridge ProConMod=$stride_mod BridgeProbe=$stride_probe"
fi

# --- Repository rules ------------------------------------------------------------------
version="$(mod_version)"
if grep -q "^## \[$version\]" CHANGELOG.md; then ok "CHANGELOG.md has an entry for version $version"; else fail "CHANGELOG.md has no '## [$version]' entry (ProConMod.Bootstrap.Version)"; fi

if git rev-parse --git-dir >/dev/null 2>&1; then
  binaries="$(git ls-files --eol | awk '$1 == "i/-text" { print $NF }')"
  if [[ -z "$binaries" ]]; then ok "no binary files tracked"; else fail "binary files tracked (game files must never be committed): $binaries"; fi
  forbidden="$(git ls-files | grep -E '\.(dll|exe|dylib|so|bundle|assets|resS|orig)$' || true)"
  if [[ -z "$forbidden" ]]; then ok "no game or build files tracked"; else fail "game or build files tracked: $forbidden"; fi
else
  skip "repository rules (not a git checkout)"
fi

# --- Against the installed game ----------------------------------------------------------
if [[ "$USE_GAME" == 1 ]] && try_find_game "$APP_ARG"; then
  if ORIGINAL="$(original_game_dll)"; then
    if (build_mod "$ORIGINAL"); then ok "ProConMod.dll compiles against $GAME_APP"; else fail "ProConMod.dll does not compile against the game"; fi
    work="$BUILD_DIR/check"
    rm -rf "$work"; mkdir -p "$work"
    cp "$MANAGED"/*.dll "$work/"
    cp "$ORIGINAL" "$work/Assembly-CSharp.dll"
    state="$(dotnet "$BUILD_DIR/patcher/Patcher.dll" status "$work/Assembly-CSharp.dll" 2>&1 || true)"
    if [[ "$state" == original ]]; then
      ok "the patcher supports this game version"
      if dotnet "$BUILD_DIR/patcher/Patcher.dll" patch "$work/Assembly-CSharp.dll" "$work/patched.dll" >/dev/null &&
         [[ "$(dotnet "$BUILD_DIR/patcher/Patcher.dll" status "$work/patched.dll")" == patched ]]; then
        ok "the patched copy reads back as patched"
      else
        fail "patching a copy of the game failed"
      fi
    else
      fail "the patcher reports this game version as: $state"
    fi
    rm -rf "$work"
  else
    skip "game checks (the game is patched and has no original backup)"
  fi
else
  skip "game checks (no game$([[ "$USE_GAME" == 0 ]] && echo ': --no-game'))"
fi

echo
if [[ "$FAILED" -eq 0 ]]; then info "All checks passed."; else die "$FAILED check(s) failed."; fi
