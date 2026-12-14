#!/usr/bin/env bash
# Tests for detect-kver.sh: picks the duolinux kernel version dir from a
# modules dir. Fixtures are temp dirs; no root, no network.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DETECT="$SCRIPT_DIR/detect-kver.sh"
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

# 1. single current kernel dir
mkdir -p "$tmp/one/7.2.11-nf"
check "single nf dir" "7.2.11-nf" "$("$DETECT" "$tmp/one" 2>/dev/null)"

# 2. newer nf kernel alongside the old one -> newest wins
mkdir -p "$tmp/two/7.2.11-nf" "$tmp/two/7.3.8-nf-va48"
check "newest nf dir wins" "7.3.8-nf-va48" "$("$DETECT" "$tmp/two" 2>/dev/null)"

# 3. nf dir preferred over a plain (stock) dir
mkdir -p "$tmp/three/6.9.1-arch-arm" "$tmp/three/7.2.11-nf"
check "nf preferred over stock" "7.2.11-nf" "$("$DETECT" "$tmp/three" 2>/dev/null)"

# 4. no nf dir -> newest dir at all
mkdir -p "$tmp/four/6.1.0" "$tmp/four/6.9.1"
check "fallback newest dir" "6.9.1" "$("$DETECT" "$tmp/four" 2>/dev/null)"

# 5. missing dir -> failure, no stdout
out="$("$DETECT" "$tmp/nope" 2>/dev/null)"
rc=$?
check "missing dir fails" "1:" "$rc:$out"

# 6. empty dir -> failure, no stdout
mkdir -p "$tmp/empty"
out="$("$DETECT" "$tmp/empty" 2>/dev/null)"
rc=$?
check "empty dir fails" "1:" "$rc:$out"

exit "$fail"
