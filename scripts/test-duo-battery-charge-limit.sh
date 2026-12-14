#!/bin/bash
# On-device verification for the Duo Lite charge-limit fix.
# Run inside the alarm user session (UPower DBus calls need polkit
# session context), e.g.:
#   systemd-run --user --wait --pipe /bin/bash /tmp/test-duo-battery-charge-limit.sh
# Exercises the full Omarchy path (omarchy-battery-limit -> UPower ->
# sysfs) and leaves the 80% limit ENABLED, which is the desired state.
set -u
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
DEV=/org/freedesktop/UPower/devices/battery_battery
SYS=/sys/class/power_supply/battery

fail=0
check() { # $1 desc, $2 expected, $3 actual
  if [ "$2" = "$3" ]; then
    echo "PASS: $1"
  else
    echo "FAIL: $1 (want=$2 got=${3:-<empty>})"
    fail=1
  fi
}
prop() { busctl get-property org.freedesktop.UPower "$DEV" org.freedesktop.UPower.Device "$1" 2>/dev/null | awk '{print $2}'; }

charge_limit=$(udevadm info "$SYS" 2>/dev/null | sed -n 's/.*CHARGE_LIMIT=//p' | head -1)
check "CHARGE_LIMIT udev prop" "75,80" "$charge_limit"
check "UPower ChargeThresholdSupported" "true" "$(prop ChargeThresholdSupported)"

# off -> kernel end threshold back to 100
/usr/share/omarchy/bin/omarchy-battery-limit off >/dev/null 2>&1; rc=$?
check "battery-limit off rc" "0" "$rc"
check "sysfs end after off" "100" "$(cat "$SYS/charge_control_end_threshold")"
check "UPower ChargeThresholdEnabled after off" "false" "$(prop ChargeThresholdEnabled)"

# on -> 80% cap (desired final state)
out=$(/usr/share/omarchy/bin/omarchy-battery-limit on 2>&1); rc=$?
check "battery-limit on rc" "0" "$rc"
[ "$rc" -ne 0 ] && echo "  on output: $out"
check "sysfs end after on" "80" "$(cat "$SYS/charge_control_end_threshold")"
check "UPower ChargeThresholdEnabled after on" "true" "$(prop ChargeThresholdEnabled)"
check "UPower ChargeEndThreshold after on" "80" "$(prop ChargeEndThreshold)"

exit "$fail"
