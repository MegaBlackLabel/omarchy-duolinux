#!/usr/bin/env bash
# Tests for ref-p2-last.sh: prints the last sector of partition 2 of a
# GPT ref image, so extract_ref does not rely on a hardcoded REF_P2_END
# (duolinux v0.2.0 rootfs is larger than v0.1.0). Fixtures are temp GPT
# images built with sgdisk; no root needed.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HELPER="$SCRIPT_DIR/ref-p2-last.sh"
fail=0

check() { # name expected actual
    if [[ "$2" == "$3" ]]; then
        echo "ok - $1"
    else
        echo "FAIL - $1: expected [$2] got [$3]"
        fail=1
    fi
}

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

# 1. explicit p2 end sector is reported verbatim
img="$tmp/two-part.img"
truncate -s 64M "$img"
sgdisk --clear --new=1:2048:+512K --typecode=1:0700 \
       --new=2:100000:120000 --typecode=2:8300 "$img" >/dev/null
check "explicit p2 end" "120000" "$("$HELPER" "$img" 2>/dev/null)"

# 2. no partition 2 -> failure, no stdout
img1="$tmp/one-part.img"
truncate -s 64M "$img1"
sgdisk --clear --new=1:2048:+512K --typecode=1:0700 "$img1" >/dev/null
out="$("$HELPER" "$img1" 2>/dev/null)"
rc=$?
check "missing p2 fails" "1:" "$rc:$out"

# 3. missing file -> failure, no stdout
out="$("$HELPER" "$tmp/nope.img" 2>/dev/null)"
rc=$?
check "missing file fails" "1:" "$rc:$out"

exit "$fail"
