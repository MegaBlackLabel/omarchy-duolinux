#!/bin/bash
# Guard omarchy-launch-shell's own startup-cover launch so it does
# not start a second cover instance when duo-startup-cover.service
# (early cover at graphical-session) already has the cover socket.
# If the early cover died, the socket is gone and launch-shell's
# cover still runs as the fallback.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-launch-shell"
[[ -f $f ]] || f=/usr/bin/omarchy-launch-shell
[[ -f $f ]] || { echo "missing launch-shell at $f" >&2; exit 1; }
if grep -q 'Duo cover socket guard' "$f"; then
    echo "already patched"
    exit 0
fi

sudo cp -n "$f" "$f.bak-duo-coverguard"
sudo python3 - "$f" <<'PY'
import sys

p = sys.argv[1]
s = open(p).read()
old = 'if [[ ! -f $session_marker || $(<"$session_marker") != "${OMARCHY_SESSION_ID:-$HYPRLAND_INSTANCE_SIGNATURE}" ]]; then'
new = (
    'if [[ ! -f $session_marker || $(<"$session_marker") != "${OMARCHY_SESSION_ID:-$HYPRLAND_INSTANCE_SIGNATURE}" ]] '
    '&& [[ ! -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr/$HYPRLAND_INSTANCE_SIGNATURE/startup-cover.sock" ]]; then '
    '# Duo cover socket guard: early cover already up (duo-startup-cover.service)'
)
assert s.count(old) == 1, "anchor not found"
open(p, "w").write(s.replace(old, new, 1))
print("patched")
PY
echo "patched $f (backup: $f.bak-duo-coverguard)"
