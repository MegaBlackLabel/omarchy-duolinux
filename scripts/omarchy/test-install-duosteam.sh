#!/usr/bin/env bash
# Tests for install-duosteam.sh --dry-run: prints the full plan (Arch
# packages, pinned runtime downloads, prefix layout) and changes nothing.
set -uo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
INSTALLER="$SCRIPT_DIR/install-duosteam.sh"
fail=0

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

out="$(HOME="$tmp" bash "$INSTALLER" --dry-run 2>&1)"
rc=$?
if [[ $rc -ne 0 ]]; then
    echo "FAIL - dry-run exit code: $rc"
    fail=1
else
    echo "ok - dry-run exit code"
fi

for needle in \
    "box64" "wine" \
    "DepotDownloader_3.4.0" "linux-arm64" \
    "dxvk-2.7.1" \
    "duosteam-run" \
    ".local/share/duosteam/prefixes" \
    "TU_DEBUG=noconform"; do
    if grep -qF -- "$needle" <<<"$out"; then
        echo "ok - plan mentions $needle"
    else
        echo "FAIL - plan missing: $needle"
        fail=1
    fi
done

if [[ -e "$tmp/.local/share/duosteam" || -e "$tmp/.local/bin/duosteam-run" ]]; then
    echo "FAIL - dry-run created files under HOME fixture"
    fail=1
else
    echo "ok - dry-run has no side effects"
fi

exit "$fail"
