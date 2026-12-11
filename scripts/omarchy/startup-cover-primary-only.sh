#!/bin/bash
# Omarchy's startup cover maps one splash window per output, so during a
# slow first boot the OMARCHY logo shows on the Duo's bottom screen too.
# Restrict the cover to the top screen (DSI-1); the deck stays dark until
# duodeck paints. Plymouth's own phase is already top-only (duo-bottom-bl).
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/shell/startup-cover.qml"
[[ -f $f ]] || { echo "missing $f" >&2; exit 1; }
if grep -q 'splashUnit > 0 && modelData.name' "$f"; then
    echo "already patched"
    exit 0
fi

sudo cp -n "$f" "$f.bak-duo"
sudo python3 - "$f" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = '      visible: splashUnit > 0'
new = '      visible: splashUnit > 0 && modelData.name === "DSI-1"  // Duo: cover on the top screen only'
assert s.count(old) == 1, "anchor not found"
open(p, 'w').write(s.replace(old, new, 1))
PY
echo "patched $f"
