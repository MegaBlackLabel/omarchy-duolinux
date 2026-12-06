#!/bin/bash
# Keep Omarchy's keyboard-panel dismiss twins off the Deck output.
#
# While a bar panel is open, Omarchy maps a transparent "dismiss" layer on
# every screen except the panel's own (Ui/KeyboardPanel.qml, namespace
# omarchy-keyboard-panel-dismiss). On the Duo that covers lowerdeck on DP-1;
# lowerdeck then remakes its layer-shell role to stay on top, which unmaps and
# remaps the deck (a visible blink). Skipping the twin on the deck output
# removes the need to restack.
#
# Usage: sudo ./keyboard-panel-no-deck-dismiss.sh [output]   (default DP-1)
# Rollback: restore the .bak-lowerdeck file printed by the script and
#   omarchy-restart-shell

set -euo pipefail

OUTPUT="${1:-DP-1}"
FILE=/usr/share/omarchy/shell/Ui/KeyboardPanel.qml
BACKUP=/var/backups/omarchy-duolite/KeyboardPanel.qml.bak-lowerdeck

if [[ ! -f $FILE ]]; then
    echo "not found: $FILE" >&2
    exit 1
fi

if grep -q "modelData.name !== \"$OUTPUT\"" "$FILE"; then
    echo "already patched for $OUTPUT"
    exit 0
fi

mkdir -p "$(dirname "$BACKUP")"
cp -a "$FILE" "$BACKUP"
echo "backup: $BACKUP"

python3 - "$FILE" "$OUTPUT" <<'PY'
import sys

path, output = sys.argv[1], sys.argv[2]
text = open(path).read()
old = "        visible: root.open && !!root.screen && modelData.name !== root.screen.name\n"
new = (
    "        // lowerdeck: the Deck output has its own input surface; a dismiss\n"
    "        // twin above it forces lowerdeck to restack (visible blink).\n"
    "        visible: root.open && !!root.screen && modelData.name !== root.screen.name\n"
    f"          && modelData.name !== \"{output}\"\n"
)
if old not in text:
    sys.exit("KeyboardPanel.qml shape changed; patch by hand")
open(path, "w").write(text.replace(old, new, 1))
PY

echo "patched $FILE for $OUTPUT"
echo "apply now: omarchy-restart-shell"
