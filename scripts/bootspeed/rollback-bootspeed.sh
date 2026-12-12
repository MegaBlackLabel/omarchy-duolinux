#!/bin/bash
# bootspeed rollback: restore the exact files apply-bootspeed.sh backed up.
# Usage: bash ~/rollback-bootspeed.sh [backup-dir]
# Default backup-dir: newest /var/backups/omarchy-duolinux/bootspeed-*/
set -u

BK=${1:-}
if [ -z "$BK" ]; then
  BK=$(ls -td /var/backups/omarchy-duolinux/bootspeed-* 2>/dev/null | head -1)
fi
[ -n "$BK" ] && [ -d "$BK" ] || { echo "ERROR: no backup dir found (pass one explicitly)" >&2; exit 1; }
echo "== restoring from $BK =="

sudo systemctl disable --now duo-diag.timer 2>/dev/null || true
sudo rm -f /etc/systemd/system/duo-diag.timer
sudo cp -a "$BK/etc-systemd/duo-warm-cache.service" /etc/systemd/system/ \
  || { echo "ERROR: restore warm-cache failed" >&2; exit 1; }
sudo cp -a "$BK/etc-systemd/duo-diag.service" /etc/systemd/system/ \
  || { echo "ERROR: restore duo-diag failed" >&2; exit 1; }
if [ -f "$BK/etc-systemd/duo-diag.timer" ]; then
  sudo cp -a "$BK/etc-systemd/duo-diag.timer" /etc/systemd/system/
fi
sudo cp -a "$BK/boot/loader.conf" /boot/loader/loader.conf \
  || { echo "ERROR: restore loader.conf failed" >&2; exit 1; }
sudo systemctl daemon-reload || { echo "ERROR: daemon-reload failed" >&2; exit 1; }
sudo systemctl enable duo-diag.service 2>/dev/null || true
sudo rm -f /etc/systemd/system/duo-warm-cache.service.bak-bootspeed \
           /etc/systemd/system/duo-diag.service.bak-bootspeed

echo "Restored. timeout now: $(sudo grep -E '^timeout' /boot/loader/loader.conf || echo '(none)')"
echo "Reboot to return to the previous boot behavior."
