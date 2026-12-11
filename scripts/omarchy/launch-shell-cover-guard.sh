#!/bin/bash
# Guard omarchy-launch-shell's own startup-cover launch so it does
# not start a second cover instance while duo-startup-cover.service
# (early cover at graphical-session) is running. If the early cover
# died, the service is inactive and launch-shell's cover still runs
# as the fallback.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/bin/omarchy-launch-shell"
[[ -f $f ]] || f=/usr/bin/omarchy-launch-shell
[[ -f $f ]] || { echo "missing launch-shell at $f" >&2; exit 1; }
if grep -q 'Duo cover guard' "$f"; then
    echo "already patched"
    exit 0
fi

sudo cp -n "$f" "$f.bak-duo-coverguard"
sudo python3 - "$f" <<'PY'
import sys

p = sys.argv[1]
s = open(p).read()
changed = []

def rep(old, new, label):
    global s
    if old not in s:
        return
    assert s.count(old) == 1, f"anchor ambiguous: {old[:70]!r}"
    s = s.replace(old, new, 1)
    changed.append(label)

cond = "! systemctl --user is-active --quiet duo-startup-cover.service"

# Fresh file: original if-line gets the service condition appended.
rep(
    'if [[ ! -f $session_marker || $(<"$session_marker") != "${OMARCHY_SESSION_ID:-$HYPRLAND_INSTANCE_SIGNATURE}" ]]; then',
    'if [[ ! -f $session_marker || $(<"$session_marker") != "${OMARCHY_SESSION_ID:-$HYPRLAND_INSTANCE_SIGNATURE}" ]] '
    f'&& {cond}; then # Duo cover guard: early cover service already running',
    "fresh guard",
)

# Already socket-guarded (first version): swap the condition.
rep(
    '&& [[ ! -S "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr/$HYPRLAND_INSTANCE_SIGNATURE/startup-cover.sock" ]]',
    f"&& {cond}",
    "socket->service guard",
)

open(p, "w").write(s)
print("patched:", ", ".join(changed) if changed else "nothing to do")
PY
echo "patched $f (backup: $f.bak-duo-coverguard)"
