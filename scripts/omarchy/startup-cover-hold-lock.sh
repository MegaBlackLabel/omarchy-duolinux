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

# 6. Cap the fake-progress start lower: Plymouth usually quits near
#    95%, which pinned the bar at its final width for the whole hold.
rep(
    "readonly property real startProgress: Math.min(Math.max(Number(splashBar) || 0, 0), 0.95)",
    "readonly property real startProgress: Math.min(Math.max(Number(splashBar) || 0, 0), 0.5)  // Duo: cap lower so the bar visibly extends",
    "progress cap",
)

# 7. Count consecutive locked polls (props may already exist from v2).
if "duoLockedPolls" not in s:
    rep(
        "  property bool duoRevealPending: false\n",
        "  property bool duoRevealPending: false\n"
        "  property int duoLockedPolls: 0\n",
        "polls prop",
    )

# 8. Reveal only after two consecutive locked polls (~2-4 s after the
#    lock engages), so the lock surface has painted before the cover
#    (and the notifications under it) can show through.
_locked_new = (
    '        if (text.includes(\'"locked":true\')) {\n'
    "          root.duoLocked = true;\n"
    "          root.duoLockedPolls++;\n"
    "          if (root.duoRevealPending && root.duoLockedPolls >= 2) reveal.start();\n"
    "        }"
)
rep(
    '        if (text.includes(\'"locked":true\')) {  // Duo: locked only, not requested\n'
    "          root.duoLocked = true;\n"
    "          if (root.duoRevealPending) reveal.start();\n"
    "        }",
    _locked_new,
    "two-poll reveal",
)
rep(
    '        if (text.includes(\'"locked":true\')) {\n'
    "          root.duoLocked = true;\n"
    "          if (root.duoRevealPending) reveal.start();\n"
    "        }",
    _locked_new,
    "two-poll reveal",
)

# 9. Socket reveal obeys the same two-poll rule.
rep(
    "            if (root.duoLocked) reveal.start();\n",
    "            if (root.duoLocked && root.duoLockedPolls >= 2) reveal.start();\n",
    "socket two-poll",
)

# 10. Timer-driven elapsed for the fake progress: the stock
#     Stopwatch is gated on !Style.reduceMotion and freezes the bar
#     when animations are disabled.
if "duoElapsed" not in s:
    rep(
        "  property int duoLockedPolls: 0\n",
        "  property int duoLockedPolls: 0\n"
        "  property real duoElapsed: 0  // Duo: Timer-driven progress clock\n",
        "duoElapsed prop",
    )
    rep(
        "    onTriggered: duoLockPoll.running = true\n"
        "  }\n",
        "    onTriggered: duoLockPoll.running = true\n"
        "  }\n"
        "\n"
        "  Timer {\n"
        "    running: true\n"
        "    repeat: true\n"
        "    interval: 100\n"
        "    onTriggered: root.duoElapsed += 0.1\n"
        "  }\n",
        "duoElapsed timer",
    )
rep(
    "const t = clock.elapsedTime / 25  // Duo: slow curve for the long lock hold",
    "const t = root.duoElapsed / 10  // Duo: Timer-driven (Stopwatch freezes under reduceMotion)",
    "timer progress",
)
rep(
    "const t = root.duoElapsed / 25  // Duo: Timer-driven (Stopwatch freezes under reduceMotion)",
    "const t = root.duoElapsed / 10  // Duo: Timer-driven (Stopwatch freezes under reduceMotion)",
    "timer progress 10s",
)

# 11. Reveal on locked polls alone: the shell's socket reveal may
#     never arrive (observed 2026-12-11: cover held to the 180 s
#     fallback, showing over the desktop after unlock).
rep(
    "          if (root.duoRevealPending && root.duoLockedPolls >= 2) reveal.start();\n",
    "          if (root.duoLockedPolls >= 2) reveal.start();  // Duo: locked alone is sufficient\n",
    "reveal on locked alone",
)
rep(
    "            if (root.duoLocked && root.duoLockedPolls >= 2) reveal.start();\n",
    "            if (root.duoLocked && root.duoLockedPolls >= 2) reveal.start();  // Duo (unchanged)\n",
    "socket handler note",
)

open(p, "w").write(s)
print("patched:", ", ".join(changed) if changed else "nothing to do")
PY
echo "patched $f (backup: $f.bak-duo-lockhold)"
