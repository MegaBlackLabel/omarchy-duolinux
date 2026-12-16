#!/usr/bin/env bash
# ref-p2-last.sh <disk-image>
#
# Print the last sector of partition 2 (the STORAGE rootfs) of a GPT
# ref image. Exit 1 with no output when the image or partition is
# missing/invalid.
#
# Lets build-alarm-duolite.sh extract the p2 rootfs from newer
# duolinux ref images (v0.2.0 rootfs is 14.1 GiB vs v0.1.0's 11.7 GiB)
# without a hardcoded REF_P2_END.
set -u

img="${1:-}"
if [[ -z "$img" || ! -f "$img" ]] || ! command -v sgdisk >/dev/null 2>&1; then
    exit 1
fi

out="$(sgdisk -i 2 "$img" 2>/dev/null)" || exit 1
end="$(printf '%s\n' "$out" | awk '/^Last sector/ {print $3}')"

if [[ ! "$end" =~ ^[0-9]+$ ]]; then
    exit 1
fi
printf '%s\n' "$end"
