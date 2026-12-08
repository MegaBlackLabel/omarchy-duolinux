#!/bin/bash
# The Duo's lower deck is DRM connector DP-1. Omarchy's external-monitor probe
# counts it as an external display, so the clamshell watcher disables DSI-1 on
# lid close and leaves DP-1 lit. Add DP-1 to the built-in exclusions.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-hw-external-monitors"
[[ -f $f ]] || { echo "missing $f" >&2; exit 1; }
if grep -q -- '-DP-1/status' "$f"; then
    echo "already patched"
    exit 0
fi

sudo cp -n "$f" "$f.bak-duo"
sudo python3 - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = '  [[ $status =~ -(eDP|LVDS|DSI)-[^/]+/status$ ]] && continue'
new = old + '\n  # Duo: DP-1 is the built-in lower deck, not an external monitor.\n  [[ $status =~ -DP-1/status$ ]] && continue'
assert old in s, "anchor not found"
open(p, 'w').write(s.replace(old, new, 1))
PY
echo "patched $f"
