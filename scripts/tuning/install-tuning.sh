#!/bin/bash
# Tuning install (root): packaged text-size ceiling patches, sysctl,
# governor backend. Run on the Duo:  sudo bash ~/install-tuning.sh
# Pre-staged in ~/: duo-governor-apply, duo-governor.service,
# 49-duo-governor.rules (from scripts/tuning/ in omarchy-duolinux).
# The user-side helper (~/.local/bin/duo-governor-config) and QML come
# from the overlay deploy, not this script.
# Every touched file gets a *.bak-tuning sidecar (first run only); repo
# sources live in scripts/tuning/. Safe to re-run.
set -eu

BK=/var/backups/omarchy-duolinux/tuning-$(date +%Y%m%d-%H%M%S)
mkdir -p "$BK"

for f in /home/alarm/duo-governor-apply /home/alarm/duo-governor.service \
         /home/alarm/49-duo-governor.rules; do
  [ -f "$f" ] || { echo "ERROR: missing staged file $f (see header)" >&2; exit 1; }
done
echo "== backup dir: $BK =="
cp -a /usr/bin/omarchy-display-text-size "$BK/" || true
cp -a /usr/share/omarchy/shell/plugins/panels/monitor/Panel.qml "$BK/" || true
for f in /etc/sysctl.d/zz-duo-tuning.conf /etc/sysctl.d/99-duo-tuning.conf \
         /etc/systemd/system/duo-governor.service /etc/systemd/system/duo-governor.path \
         /usr/local/bin/duo-governor-apply; do
  [ -f "$f" ] && cp -a "$f" "$BK/" || true
done

echo "== 1) text-size ceiling 20 -> 26 =="
[ -f /usr/bin/omarchy-display-text-size.bak-tuning ] || \
  cp -a /usr/bin/omarchy-display-text-size /usr/bin/omarchy-display-text-size.bak-tuning
sed -i 's/^MAX=20/MAX=26/; s/from 9 to 20 (px)/from 9 to 26 (px)/' \
  /usr/bin/omarchy-display-text-size
grep -qE '^MAX=26$' /usr/bin/omarchy-display-text-size || { echo "ERROR: CLI patch failed" >&2; exit 1; }
grep -E '^MAX=' /usr/bin/omarchy-display-text-size
PANEL=/usr/share/omarchy/shell/plugins/panels/monitor/Panel.qml
[ -f "$PANEL.bak-tuning" ] || cp -a "$PANEL" "$PANEL.bak-tuning"
sed -i 's/\[9, 10, 11, 12, 14, 16, 20\]/[9, 10, 11, 12, 14, 16, 20, 26]/' "$PANEL"
grep -q '20, 26\]' "$PANEL" || { echo "ERROR: Panel.qml patch failed" >&2; exit 1; }
grep -E 'textSizeStops:' "$PANEL" | head -1

echo "== 2) sysctl (zram stays Omarchy's intentional lzo-rle drop-in) =="
if [ -f /etc/sysctl.d/zz-duo-tuning.conf.bak-tuning ]; then
  :
elif [ -f /etc/sysctl.d/zz-duo-tuning.conf ]; then
  cp -a /etc/sysctl.d/zz-duo-tuning.conf /etc/sysctl.d/zz-duo-tuning.conf.bak-tuning
fi
rm -f /etc/sysctl.d/99-duo-tuning.conf
cat > /etc/sysctl.d/zz-duo-tuning.conf <<'EOF'
# Duo Lite tuning: keep SD-backed page cache longer; use zram under pressure.
# zz- prefix: must sort after 99-omarchy-sysctl.conf (swappiness=1 there).
vm.vfs_cache_pressure = 50
vm.swappiness = 10
EOF
sysctl -w vm.vfs_cache_pressure=50 vm.swappiness=10 || true
# NOTE: no zram-generator.conf override. Omarchy ships
# /usr/lib/systemd/zram-generator.conf.d/90-omarchy.conf pinning lzo-rle
# deliberately (latency), and it wins over /etc/systemd/zram-generator.conf.

echo "== 3) governor backend =="
install -m755 /home/alarm/duo-governor-apply /usr/local/bin/duo-governor-apply
install -m644 /home/alarm/duo-governor.service /etc/systemd/system/duo-governor.service
if [ -f /etc/polkit-1/rules.d/49-duo-governor.rules.bak-tuning ]; then
  :
elif [ -f /etc/polkit-1/rules.d/49-duo-governor.rules ]; then
  cp -a /etc/polkit-1/rules.d/49-duo-governor.rules /etc/polkit-1/rules.d/49-duo-governor.rules.bak-tuning
fi
install -m644 /home/alarm/49-duo-governor.rules /etc/polkit-1/rules.d/49-duo-governor.rules
install -d -o alarm -g alarm /home/alarm/.local/state/omarchy
STATE=/home/alarm/.local/state/omarchy/governor-mode
if [ ! -f "$STATE" ]; then
  printf 'performance\n' > "$STATE"
  chown alarm:alarm "$STATE"
fi

systemctl daemon-reload
systemctl disable --now duo-governor.path 2>/dev/null || true
rm -f /etc/systemd/system/duo-governor.path
systemctl enable duo-governor.service
systemctl restart duo-governor.service
echo "governor cpu: $(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor)"
echo "governor gpu: $(cat /sys/class/devfreq/*.gpu/governor)"

echo "DONE. Backups: $BK (timestamped) + *.bak-tuning sidecars (first-run originals)"
echo "Rollback: restore packaged files from $BK, rm /etc/sysctl.d/zz-duo-tuning.conf,"
echo "  disable duo-governor.service + rm governor unit/rule, daemon-reload, reboot."
