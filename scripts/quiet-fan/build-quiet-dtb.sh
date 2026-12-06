#!/bin/bash
# Rebuild the merged quiet-fan DTB from the overlay + stock blob. Box only.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
STOCK=$HERE/backups/sm6125-retroid-pocket-duo-lite.dtb.stock
OUT=$HERE/artifacts
mkdir -p "$OUT"
dtc -@ -I dts -O dtb -o "$OUT/quiet-fan.dtbo" "$HERE/src/quiet-fan.dtso"
fdtoverlay -i "$STOCK" -o "$OUT/sm6125-retroid-pocket-duo-lite-quiet.dtb" "$OUT/quiet-fan.dtbo"
sha256sum "$STOCK" "$OUT/quiet-fan.dtbo" "$OUT/sm6125-retroid-pocket-duo-lite-quiet.dtb"
echo "cooling-levels: $(fdtget -t u "$OUT/sm6125-retroid-pocket-duo-lite-quiet.dtb" /fan cooling-levels)"
