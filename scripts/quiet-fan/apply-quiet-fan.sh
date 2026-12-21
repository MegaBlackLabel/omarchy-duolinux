#!/bin/bash
# Install the quiet-fan DTB onto the Duo SD boot partition.
# REFUSES to run unless APPLY_QUIET_FAN=yes is set in the environment.
# Does not reboot. Never touches eMMC (mmcblk1).
set -euo pipefail
if [ "${APPLY_QUIET_FAN:-}" != "yes" ]; then
  echo "Refusing: set APPLY_QUIET_FAN=yes after 開発者 explicitly approves the SD /boot write."
  echo "See APPLY-AND-RECOVERY.md for the exact commands."
  exit 2
fi
echo "This wrapper is a reminder only. Use the command blocks in APPLY-AND-RECOVERY.md"
echo "so the DTB is streamed directly to the Duo and hashed at each step."
exit 2
