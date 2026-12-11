#!/bin/bash
# Hold Omarchy's startup cover until the startup lock engages.
#
# Stock behaviour: the cover reveals when the shell signals at
# desktop-ready (or after 10 s). On the Duo the startup lock engages
# much later than shell-ready (duo-lock-at-start waits for shell IPC,
# which lands ~25-100 s after Hyprland starts), so the bare desktop
# flashed on screen before the pattern lock appeared — and touches
# during that window went nowhere. This patch defers the reveal
# until `omarchy-shell lock status` reports requested/locked, with a
# 180 s unconditional fallback (e.g. duo.nolock=1 recovery boots).
#
# Run after startup-cover-primary-only.sh. Idempotent.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/shell/startup-cover.qml"
[[ -f $f ]] || { echo "missing $f" >&2; exit 1; }
if grep -q 'duoRevealPending' "$f"; then
    echo "already patched"
    exit 0
fi

sudo cp -n "$f" "$f.bak-duo-lockhold"
sudo python3 - "$f" <<'PY'
import sys

p = sys.argv[1]
s = open(p).read()

def rep(old, new):
    global s
    assert s.count(old) == 1, f"anchor not found or ambiguous: {old[:70]!r}"
    s = s.replace(old, new, 1)

# 1. State properties next to coverOpacity.
rep(
    "  property real coverOpacity: 1\n",
    "  property real coverOpacity: 1\n"
    "\n"
    "  // Duo: hold the cover until the startup lock engages, so the\n"
    "  // desktop never flashes between shell-ready (reveal) and lock.\n"
    "  property bool duoLocked: false\n"
    "  property bool duoRevealPending: false\n",
)

# 2. Defer the socket reveal until locked.
rep(
    '          if (data === "reveal") reveal.start()\n',
    '          if (data === "reveal") {\n'
    "            if (root.duoLocked) reveal.start();\n"
    "            else root.duoRevealPending = true;\n"
    "          }\n",
)

# 3. Poll lock status; extend the unconditional fallback to 180 s.
rep(
    "  Timer {\n"
    "    running: true\n"
    "    interval: 10000\n"
    "    onTriggered: reveal.start()\n"
    "  }\n",
    "  Process {\n"
    "    id: duoLockPoll\n"
    '    command: ["bash", "-c", "export OMARCHY_PATH=${OMARCHY_PATH:-/usr/share/omarchy}; omarchy-shell lock status"]\n'
    "    stdout: StdioCollector {\n"
    "      onStreamFinished: {\n"
    "        if (text.includes('\"locked\":true') || text.includes('\"requested\":true')) {\n"
    "          root.duoLocked = true;\n"
    "          if (root.duoRevealPending) reveal.start();\n"
    "        }\n"
    "      }\n"
    "    }\n"
    "  }\n"
    "\n"
    "  Timer {\n"
    "    running: true\n"
    "    repeat: true\n"
    "    interval: 2000\n"
    "    triggeredOnStart: true\n"
    "    onTriggered: duoLockPoll.running = true\n"
    "  }\n"
    "\n"
    "  // Duo: fallback only (recovery boots without a startup lock);\n"
    "  // the lock poll above reveals as soon as the lock engages.\n"
    "  Timer {\n"
    "    running: true\n"
    "    interval: 180000\n"
    "    onTriggered: reveal.start()\n"
    "  }\n",
)

open(p, "w").write(s)
print("patched")
PY
echo "patched $f (backup: $f.bak-duo-lockhold)"
