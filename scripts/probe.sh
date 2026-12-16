#!/usr/bin/env bash
# Tests the native bridge without starting the game: lists the controllers it reads and,
# optionally, shows live input and tests the player lights and rumble.
# Usage: scripts/probe.sh [--installed] [--seconds N] [--lights] [--rumble]
#
#   --installed  test the bridge installed in the game (default: build one from source)
#   --seconds N  print button and stick changes for N seconds
#   --lights     cycle each controller's player lights through players 1-4
#   --rumble     rumble each controller's left side, then its right side
#
# Exit status: 0 if a Nintendo controller was found, 3 if none.
set -euo pipefail
# shellcheck source=common.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"

if [[ "${1:-}" == -h || "${1:-}" == --help ]]; then
  sed -n '2,12p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
  exit 0
fi

BRIDGE="$BUILD_DIR/ProConBridge.bundle"
if [[ "${1:-}" == --installed ]]; then
  shift
  find_game "" >&2
  BRIDGE="$PLUGINS/ProConBridge.bundle"
  [[ -d "$BRIDGE" ]] || die "The mod is not installed in $GAME_APP."
elif stale "$BRIDGE/Contents/MacOS/ProConBridge" "$REPO_ROOT/src/ProConBridge"; then
  info "Building ProConBridge.bundle" >&2
  build_bridge
fi

if stale "$BUILD_DIR/BridgeProbe" "$REPO_ROOT/tools/BridgeProbe"; then
  info "Building BridgeProbe" >&2
  build_probe
fi

exec "$BUILD_DIR/BridgeProbe" "$BRIDGE" "$@"
