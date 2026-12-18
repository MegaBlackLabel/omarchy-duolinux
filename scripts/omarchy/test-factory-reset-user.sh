#!/usr/bin/env bash
# Tests for duo-factory-reset --user (provisioning Phase 1): writes the
# wipe-pending + pending flags for the next boot's duo-provision-reset
# service. Fixtures are temp dirs; the positive case needs passwordless
# sudo and is skipped (pass) where unavailable.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
RESET="$SCRIPT_DIR/../../overlay/alarm/.local/bin/duo-factory-reset"
fail=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export DUO_PROVISION_STATE="$tmp/state"
mkdir -p "$HOME" "$DUO_PROVISION_STATE"

check() { # name expected actual
    if [[ "$2" == "$3" ]]; then
        echo "ok - $1"
    else
        echo "FAIL - $1: expected [$2] got [$3]"
        fail=1
    fi
}

# 1. no owner recorded -> refuse, no flags written
out="$(bash "$RESET" --user --yes 2>&1)"; rc=$?
check "no-owner refuses" "1:absent" "$rc:$(test -e "$DUO_PROVISION_STATE/wipe-pending" && echo present || echo absent)"

# 2. owner recorded but confirmation declined -> abort, no flags
printf 'testowner 1000\n' > "$DUO_PROVISION_STATE/owner"
out="$(echo no | bash "$RESET" --user 2>&1)"; rc=$?
check "declined confirmation aborts" "1:absent" "$rc:$(test -e "$DUO_PROVISION_STATE/wipe-pending" && echo present || echo absent)"

# 3. owner recorded + confirmed -> both flags written (needs sudo)
if sudo -n true 2>/dev/null; then
    out="$(bash "$RESET" --user --yes 2>&1)"; rc=$?
    flags="$(test -e "$DUO_PROVISION_STATE/wipe-pending" && echo wipe || echo nowipe):$(test -e "$DUO_PROVISION_STATE/pending" && echo pending || echo nopending)"
    check "confirmed wipe writes flags" "0:wipe:pending" "$rc:$flags"
else
    echo "skip - confirmed wipe writes flags (no passwordless sudo)"
fi

exit "$fail"
