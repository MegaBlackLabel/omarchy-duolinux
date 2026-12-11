#!/bin/bash
# Hold Omarchy's startup cover until the startup lock engages.
#
# Stock behaviour: the cover reveals when the shell signals at
# desktop-ready (or after 10 s). On the Duo the startup lock engages
# much later than shell-ready (duo-lock-at-start waits for shell IPC,
# which lands ~25-100 s after Hyprland starts), so the bare desktop
# flashed on screen before the pattern lock appeared — and touches
# during that window went nowhere. This patch holds the reveal until
# `omarchy-shell lock status` reports the session actually locked
# (not merely requested: the ~0.7 s screen-stabilizing window would
# otherwise expose the notifications sitting under the cover), with
# a 180 s unconditional fallback (e.g. duo.nolock=1 recovery boots).
# It also slows the fake progress curve: at the stock rate the bar
# saturates at 95% within ~2 s and then sits frozen for the whole
# hold.
#
# Run after startup-cover-primary-only.sh. Idempotent per step.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/shell/startup-cover.qml"
[[ -f $f ]] || { echo "missing $f" >&2; exit 1; }

sudo cp -n "$f" "$f.bak-duo-lockhold"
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

# 1. Poll only for actually-locked (drop the requested:true trigger
#    from the first version of this patch, if present).
rep(
    """if (text.includes('"locked":true') || text.includes('"requested":true')) {""",
    """if (text.includes('"locked":true')) {  // Duo: locked only, not requested""",
    "locked-only poll",
)

# 2. Slow the fake progress curve (stock saturates in ~2 s).
rep(
    "const t = clock.elapsedTime / 0.5",
    "const t = clock.elapsedTime / 25  // Duo: slow curve for the long lock hold",
    "slow progress",
)

# 3. State properties next to coverOpacity. Guarded: the anchor line
#    itself survives patching, so skip when already inserted.
if "property bool duoLocked" not in s:
    rep(
        "  property real coverOpacity: 1\n",
        "  property real coverOpacity: 1\n"
        "\n"
        "  // Duo: hold the cover until the startup lock engages, so the\n"
        "  // desktop never flashes between shell-ready (reveal) and lock.\n"
        "  property bool duoLocked: false\n"
        "  property bool duoRevealPending: false\n",
        "state props",
    )

# 4. Defer the socket reveal until locked.
rep(
    '          if (data === "reveal") reveal.start()\n',
    '          if (data === "reveal") {\n'
    "            if (root.duoLocked) reveal.start();\n"
    "            else root.duoRevealPending = true;\n"
    "          }\n",
    "deferred reveal",
)

# 5. Lock poll + extend the unconditional fallback to 180 s.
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
    "        if (text.includes('\"locked\":true')) {\n"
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
    "lock poll",
)

open(p, "w").write(s)
print("patched:", ", ".join(changed) if changed else "nothing to do")
PY
echo "patched $f (backup: $f.bak-duo-lockhold)"
