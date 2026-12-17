#!/usr/bin/env bash
# Disable the Omarchy agents bar panel on the Duo Lite.
#
# The panel's Main.qml runs omarchy-agent-usage-update on a 900 s timer
# (each sweep burns ~20 s CPU across 23 provider collectors) and reruns
# limits-only probes every 30 s for any provider whose endpoint could not
# be reached (retryAdvised). With no agent accounts configured on the Duo
# that retry never clears, so this battery-constrained handheld wakes
# constantly for usage data nobody displays here.
#
# Disabling uses shell.json's disabledPlugins list (the same mechanism
# duo-lock-install uses for omarchy.lock). Idempotent; backs up shell.json
# once. Restart the shell afterwards (omarchy-restart-shell) to apply.
set -euo pipefail

SHELL_JSON="${HOME}/.config/omarchy/shell.json"
[[ -f "$SHELL_JSON" ]] || { echo "no shell.json at $SHELL_JSON" >&2; exit 1; }

python3 - "$SHELL_JSON" <<'PYEOF'
import json, shutil, sys

path = sys.argv[1]
with open(path) as f:
    data = json.load(f)

disabled = data.setdefault("disabledPlugins", [])
if "omarchy.agents" in disabled:
    print("omarchy.agents already in disabledPlugins")
    sys.exit(0)

shutil.copy2(path, path + ".bak-agents-disable")
disabled.append("omarchy.agents")
with open(path, "w") as f:
    json.dump(data, f, indent=2)
    f.write("\n")
print("omarchy.agents added to disabledPlugins (backup: shell.json.bak-agents-disable)")
PYEOF
echo "restart the shell to apply: omarchy-restart-shell"
