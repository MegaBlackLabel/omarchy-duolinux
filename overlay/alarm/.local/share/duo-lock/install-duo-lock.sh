#!/bin/bash
# Install/refresh the duo.lock plugin clone (Omarchy lock + pattern pad) and
# enable it, disabling the stock omarchy.lock. Run as the desktop user.
#
# Prerequisites: /usr/local/bin/duo-pattern* (duo-patternd/client) installed
# by the image system overlay, and tools/pattern-view/{Service,PatternView}.qml and
# lockBranch.js next to this script.
set -euo pipefail

here=$(cd -- "$(dirname -- "$0")" && pwd)
stock=/usr/share/omarchy/shell/plugins/lock
dest="$HOME/.config/omarchy/plugins/duo.lock"
shell_json="$HOME/.config/omarchy/shell.json"

[ -d "$stock" ] || { echo "missing $stock" >&2; exit 1; }
[ -f "$here/Service.qml" ] && [ -f "$here/PatternView.qml" ] && [ -f "$here/lockBranch.js" ] || {
  echo "missing Service.qml / PatternView.qml / lockBranch.js in $here" >&2
  exit 1
}

mkdir -p "$(dirname "$dest")"
if [ ! -d "$dest" ]; then
  cp -a "$stock" "$dest"
fi
# The stock manifest still carries id omarchy.lock, which the registry
# reserves for first-party plugins and rejects. Stamp the clone identity.
python3 - "$dest/manifest.json" <<'PYEOF'
import json, sys, pathlib
p = pathlib.Path(sys.argv[1])
d = json.loads(p.read_text())
d["id"] = "duo.lock"
d.setdefault("omarchy", {})["clonedFrom"] = "omarchy.lock"
p.write_text(json.dumps(d, indent=2) + "\n")
PYEOF
install -m 644 "$here/Service.qml" "$dest/Service.qml"
install -m 644 "$here/PatternView.qml" "$dest/PatternView.qml"
install -m 644 "$here/LockView.qml" "$dest/LockView.qml"
install -m 644 "$here/lockBranch.js" "$dest/lockBranch.js"

python3 - "$shell_json" <<'PY'
import json, sys, pathlib
p = pathlib.Path(sys.argv[1])
d = json.loads(p.read_text())
plugins = d.setdefault("plugins", [])
if not any(p.get("id") == "duo.lock" for p in plugins):
    plugins.append({"id": "duo.lock"})
disabled = d.setdefault("disabledPlugins", [])
if "omarchy.lock" not in disabled:
    disabled.append("omarchy.lock")
restores = d.setdefault("cloneSourceRestores", [])
if "duo.lock" not in restores:
    restores.append("duo.lock")
p.write_text(json.dumps(d, indent=2) + "\n")
print("shell.json: duo.lock enabled, omarchy.lock disabled")
PY

export OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
omarchy-shell shell reloadConfig >/dev/null 2>&1 || true
echo "duo.lock installed in $dest"
