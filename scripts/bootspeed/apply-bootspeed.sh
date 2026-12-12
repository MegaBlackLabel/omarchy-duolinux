#!/bin/bash
# bootspeed: apply boot-time reductions on the Duo Lite.
# Run as alarm in a terminal on the device:  bash ~/apply-bootspeed.sh
# (sudo will prompt for the alarm password in YOUR terminal.)
#
# Backs up everything it touches to /var/backups/omarchy-duolinux/bootspeed-<ts>/
# plus *.bak-bootspeed sidecars, then prints the rollback command.
# Roll back any time with:  bash ~/rollback-bootspeed.sh [backup-dir]
set -u

TS=$(date +%Y%m%d-%H%M%S)
BK=/var/backups/omarchy-duolinux/bootspeed-$TS
die() { echo "ERROR: $*" >&2; echo "Backup so far: $BK (nothing else applied after this point)"; exit 1; }

echo "== backup -> $BK =="
sudo mkdir -p "$BK/boot" "$BK/etc-systemd" || die "mkdir backup dir"
sudo cp -a /boot/loader/loader.conf "$BK/boot/loader.conf" || die "backup loader.conf"
sudo cp -a /etc/systemd/system/duo-warm-cache.service "$BK/etc-systemd/" || die "backup warm-cache"
sudo cp -a /etc/systemd/system/duo-diag.service "$BK/etc-systemd/" || die "backup duo-diag"
if [ -f /etc/systemd/system/duo-diag.timer ]; then
  sudo cp -a /etc/systemd/system/duo-diag.timer "$BK/etc-systemd/"
fi
echo "backups ok"

echo "== 1) warm-cache: read session-critical binaries before the QML bulk =="
sudo cp -a /etc/systemd/system/duo-warm-cache.service \
  /etc/systemd/system/duo-warm-cache.service.bak-bootspeed || die "sidecar warm-cache"
sudo python3 - <<'PY' || die "patch warm-cache"
p = '/etc/systemd/system/duo-warm-cache.service'
s = open(p).read()
old = "for b in /usr/bin/Hyprland /usr/bin/quickshell; do"
new = ("for b in /usr/bin/Hyprland /usr/bin/quickshell /usr/bin/uwsm /bin/login "
       "/usr/bin/dbus-broker /usr/lib/systemd/systemd /usr/bin/fcitx5 "
       "/usr/bin/wireplumber /usr/bin/pipewire; do")
assert old in s, "warm-cache binary list anchor not found (already patched?)"
s = s.replace(old, new)
anchor = 'cat "$HOME/.local/share/duo-cover/duo-cover.qml" >/dev/null 2>&1; true'
pam = ('for m in /usr/lib/security/pam_unix.so /usr/lib/security/pam_systemd.so; '
       'do [ -f "$m" ] && cat "$m" >/dev/null 2>&1; done; ')
assert anchor in s, "warm-cache tail anchor not found"
s = s.replace(anchor, pam + anchor)
open(p, 'w').write(s)
print("warm-cache patched")
PY

echo "== 2) duo-diag: sleep-30 oneshot -> timer at 90s after boot =="
sudo cp -a /etc/systemd/system/duo-diag.service \
  /etc/systemd/system/duo-diag.service.bak-bootspeed || die "sidecar duo-diag"
sudo python3 - <<'PY' || die "patch duo-diag"
p = '/etc/systemd/system/duo-diag.service'
s = open(p).read()
s = s.replace("ExecStartPre=/usr/bin/sleep 30\n", "")
i = s.find("[Install]")
if i >= 0:
    s = s[:i].rstrip() + "\n"
open(p, 'w').write(s)
print("duo-diag.service patched")
PY
sudo tee /etc/systemd/system/duo-diag.timer >/dev/null <<'EOF' || die "write timer"
[Unit]
Description=Run Duo Lite hardware report 90s after boot (bootspeed)

[Timer]
OnBootSec=90s
Unit=duo-diag.service

[Install]
WantedBy=timers.target
EOF
echo "duo-diag.timer written"

echo "== 3) loader timeout -> 1 =="
echo "before: $(sudo grep -E '^timeout' /boot/loader/loader.conf || echo '(none)')"
sudo sed -i 's/^timeout .*/timeout 1/' /boot/loader/loader.conf || die "loader.conf sed"
echo "after:  $(sudo grep -E '^timeout' /boot/loader/loader.conf || echo '(none)')"

echo "== reload units =="
sudo systemctl daemon-reload || die "daemon-reload"
sudo systemctl disable duo-diag.service 2>/dev/null || true
sudo systemctl enable --now duo-diag.timer || die "enable timer"

echo
echo "DONE. Backup dir: $BK"
echo "Rollback:  bash ~/rollback-bootspeed.sh $BK"
echo "Next: reboot the Duo, then check with: systemd-analyze time (expect kernel+userspace total below 1min 40s, logo-off ~48s or less)"
