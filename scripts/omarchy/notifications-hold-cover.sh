#!/bin/bash
# Hide notification cards while Omarchy's startup cover is up.
#
# The notifications window already layers below the cover while
# bootIntro.startupPending is set, but that flag clears when the
# shell is ready — long before our cover-hold patch reveals (it
# waits for the startup lock). The window then promotes itself to
# Overlay, above the cover, for the whole remaining hold.
# Gate card display on the cover socket's existence instead:
# cards stay queued underneath and appear after the cover is gone.
#
# Run after startup-cover-hold-lock.sh. Idempotent per step.
set -euo pipefail

f="${OMARCHY_PATH:-/usr/share/omarchy}/shell/plugins/notifications/Service.qml"
[[ -f $f ]] || { echo "missing $f" >&2; exit 1; }

sudo cp -n "$f" "$f.bak-duo-coverhold"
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

# 1. State + poll for the cover socket (guarded: anchor survives).
if "duoCoverUp" not in s:
    rep(
        "  // Injected by omarchy-shell (the first-party service loader).\n"
        "  property var shell: null\n",
        "  // Injected by omarchy-shell (the first-party service loader).\n"
        "  property var shell: null\n"
        "\n"
        "  // Duo: hide notification cards while the startup cover is up\n"
        "  // (the cover now holds until the startup lock engages, long\n"
        "  // after bootIntro.startupPending clears and this window would\n"
        "  // otherwise promote itself above the cover to Overlay).\n"
        "  property bool duoCoverUp: true  // Duo: fail-closed until first poll\n"
        "\n"
        "  Process {\n"
        "    id: duoCoverPoll\n"
        '    command: ["bash", "-c", "test -S \\"$XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/startup-cover.sock\\" && echo up || echo down"]\n'
        "    stdout: StdioCollector {\n"
        "      onStreamFinished: service.duoCoverUp = text.includes(\"up\")\n"
        "    }\n"
        "  }\n"
        "\n"
        "  Timer {\n"
        "    running: true\n"
        "    repeat: true\n"
        "    interval: 2000\n"
        "    triggeredOnStart: true\n"
        "    onTriggered: duoCoverPoll.running = true\n"
        "  }\n",
        "cover poll",
    )

# 1b. Already-installed files from the first version default false:
#     cards could flash in the ~2 s before the first poll completes.
rep(
    "property bool duoCoverUp: false",
    "property bool duoCoverUp: true  // Duo: fail-closed until first poll",
    "fail-closed default",
)

# 2. Gate the deck's visibility on cover-up.
rep(
    "      readonly property bool hasSomethingToShow: showingNotifications && toasts.count > 0\n",
    "      readonly property bool hasSomethingToShow: showingNotifications && toasts.count > 0 && !service.duoCoverUp  // Duo\n",
    "hasSomethingToShow gate",
)

# 3. Gate the card clipper itself (the window stays mapped for
#    layout; only the cards are hidden).
rep(
    "        id: clipper\n"
    "        visible: surface.showingNotifications\n",
    "        id: clipper\n"
    "        visible: surface.showingNotifications && !service.duoCoverUp  // Duo\n",
    "clipper gate",
)

open(p, "w").write(s)
print("patched:", ", ".join(changed) if changed else "nothing to do")
PY
echo "patched $f (backup: $f.bak-duo-coverhold)"
