#!/bin/bash
# Let slightly drifting finger taps on the Omarchy bar still click widgets.
#
# The bar's drag gestures use a 4 logical px threshold (Bar.qml
# `Style.space(4)` in two places). A finger tap normally drifts a few px, so
# the press is taken as a reorder/bar-move drag and the click is suppressed:
# the panel never opens, and with a window under the bar the stray press
# lands there instead. Upstream: omarchy issue #20310, fix PR #20316.
#
# This applies PR #20316's two-line change: Qt's platform drag distance
# (10 px on this Qt) instead of 4 px. The file is owned by the `omarchy`
# package, so re-run this after every omarchy upgrade that touches Bar.qml.
#
# Usage: sudo ./bar-touch-drag-threshold.sh
# Rollback:
#   sudo cp /var/backups/omarchy-duolinux/Bar.qml.bak-touchdrag \
#     /usr/share/omarchy/shell/plugins/bar/Bar.qml
#   omarchy-restart-shell

set -euo pipefail

FILE=/usr/share/omarchy/shell/plugins/bar/Bar.qml
BACKUP=/var/backups/omarchy-duolinux/Bar.qml.bak-touchdrag

if [[ ! -f $FILE ]]; then
    echo "not found: $FILE" >&2
    exit 1
fi

if grep -q 'styleHints.startDragDistance' "$FILE"; then
    echo "already patched: $FILE"
    exit 0
fi

if ! grep -q 'dragThreshold: Style.space(4)' "$FILE"; then
    echo "expected dragThreshold line not found in $FILE" >&2
    exit 1
fi

mkdir -p "$(dirname "$BACKUP")"
cp -a "$FILE" "$BACKUP"
echo "backup: $BACKUP"

python3 - "$FILE" <<'PY'
import sys

path = sys.argv[1]
text = open(path).read()
old = "readonly property real dragThreshold: Style.space(4)"
new = "readonly property real dragThreshold: Application.styleHints.startDragDistance"
count = text.count(old)
if count != 2:
    sys.exit(f"expected 2 occurrences of the 4px threshold, found {count}")
open(path, "w").write(text.replace(old, new))
PY

echo "patched: $FILE (restart the shell: omarchy-restart-shell)"
