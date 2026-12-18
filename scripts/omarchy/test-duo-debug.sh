#!/usr/bin/env bash
# Tests for duo-debug (provisioning Phase 2): syncs the alarm NOPASSWD
# sudoers drop-in to the debug flag / duo.debug=1 cmdline. Fixtures are
# temp dirs via env overrides; no root needed.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEBUG="$SCRIPT_DIR/../../image-build/overlay/usr/local/bin/duo-debug"
fail=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export DUO_PROVISION_STATE="$tmp/state"
export DUO_SUDOERS_FILE="$tmp/sudoers.d/zz-alarm-nopasswd"
export DUO_CMDLINE_FILE="$tmp/cmdline"
mkdir -p "$DUO_PROVISION_STATE" "$(dirname "$DUO_SUDOERS_FILE")"
printf '' > "$DUO_CMDLINE_FILE"

check() { # name expected actual
    if [[ "$2" == "$3" ]]; then
        echo "ok - $1"
    else
        echo "FAIL - $1: expected [$2] got [$3]"
        fail=1
    fi
}
dropin() { test -f "$DUO_SUDOERS_FILE" && echo present || echo absent; }

# 1. no flag, plain cmdline -> apply removes/absents drop-in
bash "$DEBUG" apply >/dev/null 2>&1
check "apply without flag: absent" "absent" "$(dropin)"

# 2. flag on -> apply installs drop-in for alarm
touch "$DUO_PROVISION_STATE/debug"
bash "$DEBUG" apply >/dev/null 2>&1
check "apply with flag: present" "present" "$(dropin)"
check "drop-in content" "alarm ALL=(ALL) NOPASSWD: ALL" "$(grep -E '^alarm ' "$DUO_SUDOERS_FILE" 2>/dev/null)"
printf 'mbl 1001\n' > "$DUO_PROVISION_STATE/owner"
bash "$DEBUG" apply >/dev/null 2>&1
check "owner line in drop-in" "mbl ALL=(ALL) NOPASSWD: ALL" "$(grep -E '^mbl ' "$DUO_SUDOERS_FILE" 2>/dev/null)"
rm -f "$DUO_PROVISION_STATE/owner"

# 3. flag off -> apply removes drop-in
rm -f "$DUO_PROVISION_STATE/debug"
bash "$DEBUG" apply >/dev/null 2>&1
check "apply after flag off: absent" "absent" "$(dropin)"

# 4. cmdline duo.debug=1 without flag -> installed
printf 'quiet splash duo.debug=1\n' > "$DUO_CMDLINE_FILE"
bash "$DEBUG" apply >/dev/null 2>&1
check "apply with cmdline debug: present" "present" "$(dropin)"

# 5. on/off helpers toggle the flag file
printf 'quiet splash\n' > "$DUO_CMDLINE_FILE"
bash "$DEBUG" on >/dev/null 2>&1
check "on writes flag" "present" "$(test -f "$DUO_PROVISION_STATE/debug" && echo present || echo absent)"
bash "$DEBUG" off >/dev/null 2>&1
check "off removes flag and drop-in" "absent:absent" "$(test -f "$DUO_PROVISION_STATE/debug" && echo present || echo absent):$(dropin)"

exit "$fail"
