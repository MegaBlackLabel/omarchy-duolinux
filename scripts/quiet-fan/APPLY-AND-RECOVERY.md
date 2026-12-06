# Quiet fan DTB — backup, apply, recovery

> Update 2026-12-06 11:26 JST Asia/Tokyo (read-only): the live Duo
> `/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb` sha256 is
> `3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0`
> (the quiet artifact). Stock is
> `/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock`
> (`c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9`).
> The "PREPARED ONLY" status below is stale on that point. Still get
> explicit owner approval before any further `/boot` write.

Status: PREPARED ONLY. Do not run the apply steps until れいなさん explicitly
approves writing the SD boot partition (`/boot`, mmcblk0p1, label ROCKNIX).

Never touch eMMC (`mmcblk1`, Android, ABL, mmcblk1p88, etc.).
Never write files onto mbl-zx01's disk; stream through it.
Do not auto-reboot; confirm after the copy verifies.

## What changes

Only one file on the SD FAT boot partition:

`/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb`

KERNEL, initrd, BLS/extlinux entries, ABL, and eMMC are untouched.
OpenABL loads this file via the BLS `devicetree` / extlinux `FDT` line.
A bad DTB can prevent Linux from starting, but it does not overwrite Android.

On 2026-12-05 20:06 JST a heredoc typo on the box streamed the quiet DTB into
`/tmp` on STORAGE only. `/boot` was not replaced (live hash stayed stock).
The staged `/tmp` file was deleted.

## Hashes (sha256)

| file | sha256 |
|---|---|
| stock / live DTB (2026-12-05) | `c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9` |
| quiet DTB (to install) | `3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0` |

Box paths:

- stock: `/workspace/duolite-sd/quiet-fan/backups/sm6125-retroid-pocket-duo-lite.dtb.stock`
- quiet: `/workspace/duolite-sd/quiet-fan/artifacts/sm6125-retroid-pocket-duo-lite-quiet.dtb`
- overlay source: `/workspace/duolite-sd/quiet-fan/src/quiet-fan.dtso`
- rebuild: `/workspace/duolite-sd/quiet-fan/build-quiet-dtb.sh`

## Backup plan (do this first, on approval)

1. Keep the box copy already at `backups/sm6125-retroid-pocket-duo-lite.dtb.stock`.
2. On the Duo, copy the live file to two places (same SD, two filesystems):
   - FAT `/boot`: `dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock`
   - ext4 `/` (STORAGE, mmcblk0p2): `/var/backups/omarchy-duolinux/sm6125-retroid-pocket-duo-lite.dtb.stock`
3. Verify both backups hash to the stock sha256 above.
4. Optionally also copy the stock and quiet blobs off to mbl-k12 after this.

## Exact apply commands (after backup verifies)

From the box. Stop after each lettered step if a hash does not match.
Do not reboot until れいなさん confirms the install hash.

### A. On-device backup + hash gate

    ssh -o ConnectTimeout=40 mbl-zx01 'ssh -o ConnectTimeout=20 -o BatchMode=yes alarm@10.55.0.1 sudo -n bash -s' << 'ENDREMOTE'
    set -euo pipefail
    SRC=/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
    STOCK_HASH=c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9
    boot_src=$(findmnt -n -o SOURCE /boot)
    [ "$boot_src" = "/dev/mmcblk0p1" ] || { echo "FATAL: /boot is $boot_src, not /dev/mmcblk0p1"; exit 1; }
    findmnt -n -o LABEL /boot | grep -qx ROCKNIX || { echo "FATAL: /boot label is not ROCKNIX"; exit 1; }
    have=$(sha256sum "$SRC" | awk '{print $1}')
    [ "$have" = "$STOCK_HASH" ] || { echo "FATAL: live DTB hash $have != stock $STOCK_HASH"; exit 1; }
    mkdir -p /var/backups/omarchy-duolinux
    cp -p "$SRC" /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock
    cp -p "$SRC" /var/backups/omarchy-duolinux/sm6125-retroid-pocket-duo-lite.dtb.stock
    sync
    sha256sum "$SRC" \
      /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock \
      /var/backups/omarchy-duolinux/sm6125-retroid-pocket-duo-lite.dtb.stock
    echo BACKUP_OK
    ENDREMOTE

### B. Stream the new DTB through zx01 (no zx01 disk write) into /tmp on STORAGE

    ssh -o ConnectTimeout=40 mbl-zx01 'ssh -o ConnectTimeout=20 -o BatchMode=yes alarm@10.55.0.1 "sudo -n tee /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb >/dev/null && sudo -n sha256sum /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb"' \
      < /workspace/duolite-sd/quiet-fan/artifacts/sm6125-retroid-pocket-duo-lite-quiet.dtb

Expect:

    3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0  /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb

### C. Install onto the FAT boot partition (still no reboot)

    ssh -o ConnectTimeout=40 mbl-zx01 'ssh -o ConnectTimeout=20 -o BatchMode=yes alarm@10.55.0.1 sudo -n bash -s' << 'ENDREMOTE'
    set -euo pipefail
    NEW_HASH=3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0
    STOCK_HASH=c3c1635a15f6ee05985236d9d7af83028ca9edf556cffcfd1882e80b93667cc9
    boot_src=$(findmnt -n -o SOURCE /boot)
    [ "$boot_src" = "/dev/mmcblk0p1" ] || { echo "FATAL: /boot is $boot_src"; exit 1; }
    have=$(sha256sum /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb | awk '{print $1}')
    [ "$have" = "$NEW_HASH" ] || { echo "FATAL: staged hash $have != $NEW_HASH"; exit 1; }
    bak=$(sha256sum /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock | awk '{print $1}')
    [ "$bak" = "$STOCK_HASH" ] || { echo "FATAL: on-FAT backup hash $bak"; exit 1; }
    cp /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.new
    sync
    mv -f /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.new \
          /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
    sync
    rm -f /tmp/sm6125-retroid-pocket-duo-lite-quiet.dtb
    sha256sum /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb \
      /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock
    echo INSTALL_OK — reboot only after れいなさん confirms
    ENDREMOTE

After reboot, expect:

- `/sys/firmware/devicetree/base/fan/cooling-levels` = `0 40 60 85 110 140 191`
- trip 0/1/2 on cpu-1-*-thermal = 50 / 55 / 62 C (hysteresis still 5 C)
- idle about 41-44 C: fan off (pwm1=0, fan1_input=0, cdev=0)
- passive 95 C and critical 115 C unchanged

## Recovery if Linux does not boot

OpenABL itself does not need this DTB to show its menu. Android on eMMC is untouched.

1. Fastest: hold **Vol+** at power-on. OpenABL boots Android even if Boot mode is Linux.
2. Restore the DTB on a PC (preferred):
   - Power off, remove the microSD.
   - On mbl-k12 (or any PC), mount partition 1 (FAT32, label ROCKNIX, 512 MiB).
   - Copy `dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock` over
     `dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb`
     (or copy the box file `.../backups/sm6125-retroid-pocket-duo-lite.dtb.stock`).
   - Safely eject, reinsert, boot Linux as usual (Vol- for the OpenABL menu if needed).
3. If the FAT backup is missing, use the box stock copy (hash c3c1635a...) or the
   STORAGE copy at `/var/backups/omarchy-duolinux/` after mounting p2 (STORAGE) on a PC.

Do not run `toolkit/kernel/install-patched-dtb.sh` from duolinux — that script
writes eMMC `mmcblk1p88`.

Do not flash or restore ABL for this change.

## Rollback after a successful boot

Same copy as recovery step 2, or from a running Linux:

    sudo cp -p /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock \
               /boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
    sudo sync
    # then reboot
