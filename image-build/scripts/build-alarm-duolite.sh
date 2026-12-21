#!/bin/bash
# build-alarm-duolite.sh — build an Arch Linux ARM SD image for the Retro Pocket Duo Lite.
# Host: Debian 13 x86_64 container, no udev, no vfat kernel module, ext4 loop mounts OK,
# qemu-aarch64 binfmt (F flag) registered, no systemd as PID1.
# Runs as a normal user with passwordless sudo; sudo used for privileged operations.
#
# The functions below are the build "library" (no main yet).  A later main() will
# call:  preflight → extract_ref → make_disk → make_boot_fat → assemble → outputs.

set -euo pipefail
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

# ---------------------------------------------------------------- inputs ---
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -- "$SCRIPT_DIR/../.." && pwd)"
WORK="${WORK:-$HOME/duolite-sd/work}"
ALARM_TGZ="${ALARM_TGZ:-$HOME/duolite-sd/downloads/ArchLinuxARM-aarch64-latest.tar.gz}"
DUO_IMG="${DUO_IMG:-$HOME/duolite-sd/downloads/duolinux-v0.1.0-duol-sd.img}"
OVERLAY="${OVERLAY:-$SCRIPT_DIR/../overlay}"
USER_OVERLAY="${USER_OVERLAY:-$REPO_DIR/overlay/alarm}"
OUT_IMG="${OUT_IMG:-$WORK/alarm-duolite-sd.img}"
IMG_SIZE_MIB="${IMG_SIZE_MIB:-8192}"
MIRROR_BUILD="${MIRROR_BUILD:-https://fl.us.mirror.archlinuxarm.org/\$arch/\$repo}"
FORCE="${FORCE:-0}"

# Reference image layout (sectors of 512 bytes)
SEC=512
REF_P1_START=2048
REF_P1_SECTORS=1048576          # 512 MiB
REF_P2_START=1050624
REF_P2_END=25561087            # inclusive → 15059464 sectors ≈ 7.18 GiB

# ------------------------------------------------------------------- boot ---
mkdir -p "$WORK"
log() { printf '[%s] %s\n' "$(date '+%F %T %Z')" "$*"; }
trap cleanup EXIT
exec > >(tee -a "$WORK/build.log") 2>&1

# ------------------------------------------------------------- guard_path ---
# Refuse any target path that is not under the duolite-sd workspace
# (/workspace/duolite-sd/ on the old box, ~/duolite-sd/ here) or that looks
# like a raw block device.  Every losetup must be preceded by a guard_path call.
guard_path() {
    local p="${1:-}"
    if [[ -z "$p" ]]; then
        log "guard_path: empty path"; exit 1
    fi
    case "$p" in
        /dev/sd*|/dev/mmcblk*|/dev/nvme*)
            log "guard_path: raw block device disallowed: $p"; exit 1 ;;
    esac
    case "$p" in
        /workspace/duolite-sd/*|/home/*/duolite-sd/*) : ;;
        *) log "guard_path: outside allowed root: $p"; exit 1 ;;
    esac
}

# (caller must append the printed device to LOOPDEVS; $(...) runs in a subshell)
# Attach a loop device ONLY for a regular file under /workspace/duolite-sd/ and
# double-check the kernel's view of the backing file afterwards.
safe_losetup() {   # usage: safe_losetup FILE [losetup opts...]  -> prints /dev/loopN
    local f="$1"; shift
    guard_path "$f"
    [[ -f "$f" && ! -L "$f" ]] || { log "safe_losetup: not a regular file: $f"; exit 1; }
    local l back
    l="$(sudo losetup --find --show "$@" "$f")"
    [[ "$l" == /dev/loop[0-9]* ]] || { log "safe_losetup: unexpected device $l"; exit 1; }
    back="$(sudo losetup -n -O BACK-FILE "$l" | sed 's/ *$//')"
    case "$back" in
        /workspace/duolite-sd/*|/home/*/duolite-sd/*) : ;;
        *) log "safe_losetup: $l backed by $back (outside workspace)"; exit 1 ;;
    esac
    echo "$l"
}

# Remove target directories that collide with symlinks in a source tree
# being copied over it: cp -a cannot replace a directory with a symlink
# (e.g. overlay usr/lib/firmware/ath10k -> updates/ath10k over the
# directory shipped by the ALARM tarball).
remove_symlink_conflicts() {  # usage: remove_symlink_conflicts SRC DST
    local src="$1" dst="$2" link rel
    while IFS= read -r -d '' link; do
        rel="${link#"$src"/}"
        if [[ -d "$dst/$rel" && ! -L "$dst/$rel" ]]; then
            sudo rm -rf "$dst/$rel"
        fi
    done < <(find "$src" -type l -print0)
}

# ---------------------------------------------------------------- cleanup ---
# Track everything we touched so we can roll back on any failure.  Mounts are
# unmounted (lazily if needed) in reverse order, then loop devices detached.
LOOPDEVS=()
MOUNTS=()
cleanup() {
    local rc=$?
    set +e
    log "cleanup: rc=$rc"
    local i
    if [[ ${#MOUNTS[@]} -gt 0 ]]; then
        for ((i=${#MOUNTS[@]}-1; i>=0; i--)); do
            local m="${MOUNTS[$i]}"
            log "cleanup: unmount $m"
            sudo umount "$m" 2>/dev/null || sudo umount -l "$m" 2>/dev/null || true
        done
    fi
    MOUNTS=()
    if [[ ${#LOOPDEVS[@]} -gt 0 ]]; then
        for ((i=${#LOOPDEVS[@]}-1; i>=0; i--)); do
            local l="${LOOPDEVS[$i]}"
            log "cleanup: detach $l"
            sudo losetup -d "$l" 2>/dev/null || true
        done
    fi
    LOOPDEVS=()
    exit $rc
}

# -------------------------------------------------------------- preflight ---
preflight() {
    log "preflight: checking required tools"
    local t
    for t in sgdisk mkfs.ext4 mkfs.vfat mmd mcopy bsdtar xz zstd losetup \
             arch-chroot bmaptool dd sha256sum truncate cp tee sudo umount mount; do
        command -v "$t" >/dev/null 2>&1 || { log "preflight: missing tool: $t"; exit 1; }
    done

    log "preflight: checking qemu-aarch64 binfmt"
    [[ -f /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] \
        || { log "preflight: qemu-aarch64 binfmt not registered"; exit 1; }
    grep -q "enabled" /proc/sys/fs/binfmt_misc/qemu-aarch64 \
        || { log "preflight: qemu-aarch64 binfmt not enabled"; exit 1; }

    log "preflight: checking inputs"
    [[ -f "$ALARM_TGZ" ]] || { log "preflight: missing $ALARM_TGZ"; exit 1; }
    [[ -f "$DUO_IMG" ]]   || { log "preflight: missing $DUO_IMG";   exit 1; }
    [[ -d "$OVERLAY" ]]   || { log "preflight: missing overlay dir $OVERLAY"; exit 1; }

    guard_path "$OUT_IMG"
    if [[ -e "$OUT_IMG" && "$FORCE" != "1" ]]; then
        log "preflight: refusing to overwrite $OUT_IMG (set FORCE=1)"; exit 1
    fi

    mkdir -p "$WORK" "$WORK/mnt-ref" "$WORK/mnt-rootfs" "$WORK/ref-boot" "$WORK/ref-root"
    log "preflight: OK"
}

# ------------------------------------------------------------- extract_ref ---
# Read (never write) the reference image:
#   p1 (FAT)  — dd to a file, then mcopy KERNEL, initrd.img, dtbs/, abl/ out.
#   p2 (ext4) — mount ro (loop, offset+sizelimit), copy kernel modules,
#               firmware, qrtr/rmtfs helpers, NetworkManager conf.
extract_ref() {
    if [[ -f "$WORK/ref-boot/KERNEL" && -d "$WORK/ref-root/usr" ]]; then
        log "extract_ref: cache hit, skipping"; return 0
    fi
    log "extract_ref: starting"

    # --- p1 (FAT): extract to a plain file, then use mtools ---
    local refp1="$WORK/ref-p1.vfat"
    guard_path "$refp1"
    log "extract_ref: dd p1 (${REF_P1_SECTORS} sectors) from $DUO_IMG"
    rm -f "$refp1"
    dd if="$DUO_IMG" of="$refp1" bs=512 skip="$REF_P1_START" count="$REF_P1_SECTORS" \
       conv=sparse status=none

    mkdir -p "$WORK/ref-boot"
    export MTOOLS_SKIP_CHECK=1
    log "extract_ref: mcopy boot files"
    mcopy -i "$refp1" ::/KERNEL     "$WORK/ref-boot/" || true
    mcopy -i "$refp1" ::/initrd.img "$WORK/ref-boot/" || true
    mcopy -s -i "$refp1" ::/dtbs    "$WORK/ref-boot/" || true
    mcopy -s -i "$refp1" ::/abl     "$WORK/ref-boot/" || true

    # --- p2 (ext4): mount ro via explicit losetup so we can track it ---
    local p2_off=$(( REF_P2_START * SEC ))
    # p2 end is detected from the ref image (v0.2.0 rootfs is larger than
    # v0.1.0); REF_P2_END is only the fallback when detection fails.
    local ref_p2_end
    ref_p2_end="$("$SCRIPT_DIR/ref-p2-last.sh" "$DUO_IMG" 2>/dev/null || true)"
    [[ "$ref_p2_end" =~ ^[0-9]+$ ]] || ref_p2_end="$REF_P2_END"
    local p2_siz=$(( (ref_p2_end - REF_P2_START + 1) * SEC ))
    local mnt="$WORK/mnt-ref"
    guard_path "$DUO_IMG"
    local loop
    loop="$(safe_losetup "$DUO_IMG" --read-only --offset "$p2_off" --sizelimit "$p2_siz")"
    LOOPDEVS+=("$loop")
    log "extract_ref: mount p2 ro ($loop) at $mnt"
    sudo mount -o ro,noload "$loop" "$mnt"
    MOUNTS+=("$mnt")

    mkdir -p "$WORK/ref-root"

    # Resolve /lib → usr/lib symlink if present.
    local libdir
    if [[ -L "$mnt/lib" ]]; then
        libdir="$(readlink -f "$mnt/lib")"
    else
        libdir="$mnt/lib"
    fi
    log "extract_ref: /lib real path: $libdir"

    # Kernel modules for the duolinux kernel (version detected from the ref
    # image modules dir, so newer duolinux ref images drop in unchanged)
    local ref_kver=""
    ref_kver="$("$SCRIPT_DIR/detect-kver.sh" "$libdir/modules" || true)"
    if [[ -n "$ref_kver" && -d "$libdir/modules/$ref_kver" ]]; then
        sudo mkdir -p "$WORK/ref-root/lib/modules"
        sudo cp -a "$libdir/modules/$ref_kver" "$WORK/ref-root/lib/modules/"
    else
        log "WARN: no kernel modules dir detected under $libdir/modules"
    fi

    # Whole firmware tree
    if [[ -d "$mnt/usr/lib/firmware" ]]; then
        sudo mkdir -p "$WORK/ref-root/usr/lib"
        sudo cp -a "$mnt/usr/lib/firmware" "$WORK/ref-root/usr/lib/"
    fi

    # QRTR / remoteproc helpers
    sudo mkdir -p "$WORK/ref-root/usr/bin"
    local b
    for b in pd-mapper qrtr-ns qrtr-cfg qrtr-lookup rmtfs tqftpserv; do
        [[ -e "$mnt/usr/bin/$b" ]] && sudo cp -a "$mnt/usr/bin/$b" "$WORK/ref-root/usr/bin/"
    done

    # libqrtr
    sudo mkdir -p "$WORK/ref-root/usr/lib"
    if [[ -e "$mnt/usr/lib/libqrtr.so.1.2" ]]; then
        sudo cp -a "$mnt/usr/lib/libqrtr.so.1.2" "$WORK/ref-root/usr/lib/"
    fi

    # NetworkManager USB0 conf (optional)
    if [[ -e "$mnt/etc/NetworkManager/conf.d/99-usb0.conf" ]]; then
        sudo mkdir -p "$WORK/ref-root/etc/NetworkManager/conf.d"
        sudo cp -a "$mnt/etc/NetworkManager/conf.d/99-usb0.conf" \
                   "$WORK/ref-root/etc/NetworkManager/conf.d/"
    fi

    sudo umount "$mnt";   unset 'MOUNTS[-1]'
    sudo losetup -d "$loop"; unset 'LOOPDEVS[-1]'
    log "extract_ref: done"
}

# --------------------------------------------------------------- make_disk ---
# Create the sparse OUT_IMG, partition it (p1 512 MiB FAT ROCKNIX, p2 STORAGE),
# and build the two payload filesystems that assemble() will dd in:
#   * $WORK/boot.vfat    — built separately by make_boot_fat
#   * $WORK/rootfs.ext4  — built here (mkfs + extract Arch ALARM + overlay + ref-root)
make_disk() {
    guard_path "$OUT_IMG"
    log "make_disk: creating $OUT_IMG (${IMG_SIZE_MIB} MiB sparse)"
    rm -f "$OUT_IMG"
    truncate -s "${IMG_SIZE_MIB}M" "$OUT_IMG"
    log "make_disk: sgdisk partitioning"
    sgdisk --clear \
        --new=1:2048:+512M --typecode=1:0700 --change-name=1:"ROCKNIX" \
        --new=2:0:0       --typecode=2:8300 --change-name=2:"STORAGE" \
        "$OUT_IMG"
    sgdisk -p "$OUT_IMG"
    P1_START=$(sgdisk -i 1 "$OUT_IMG" | awk '/First sector/ {print $3}')
    P1_LAST=$(sgdisk -i 1 "$OUT_IMG" | awk '/Last sector/ {print $3}')
    P2_START=$(sgdisk -i 2 "$OUT_IMG" | awk '/First sector/ {print $3}')
    P2_LAST=$(sgdisk -i 2 "$OUT_IMG" | awk '/Last sector/ {print $3}')
    [[ "$P1_START" == 2048 && $(( P1_LAST - P1_START + 1 )) == "$REF_P1_SECTORS" ]] \
        || { log "make_disk: unexpected p1 geometry $P1_START..$P1_LAST"; exit 1; }
    log "make_disk: p1 $P1_START..$P1_LAST  p2 $P2_START..$P2_LAST"
}

# ----------------------------------------------------------- make_boot_fat ---
# Build $WORK/boot.vfat (exactly p1-sized) and populate it with the bootloader,
# DTB, ABL tree and the three text configs (systemd-boot + extlinux + README).
make_boot_fat() {
    local boot="$WORK/boot.vfat"
    guard_path "$boot"
    local p1_bytes=$(( REF_P1_SECTORS * SEC ))
    log "make_boot_fat: creating $boot ($(( p1_bytes / 1024 / 1024 )) MiB, label ROCKNIX)"
    rm -f "$boot"
    truncate -s "$p1_bytes" "$boot"
    mkfs.vfat -F 32 -n ROCKNIX "$boot"

    export MTOOLS_SKIP_CHECK=1

    # Directories
    mmd -i "$boot" ::/loader ::/loader/entries ::/extlinux \
                   ::/dtbs   ::/dtbs/qcom

    # Boot binaries
    mcopy -o -i "$boot" "$WORK/ref-boot/KERNEL"     ::/KERNEL
    mcopy -o -i "$boot" "$WORK/ref-boot/initrd.img" ::/initrd.img

    local dtb_src="$WORK/ref-boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb"
    local quiet_dtb="${QUIET_DTB:-$REPO_DIR/scripts/quiet-fan/artifacts/sm6125-retroid-pocket-duo-lite-quiet.dtb}"
    if [[ -f "$dtb_src" ]]; then
        mcopy -o -i "$boot" "$dtb_src" "::/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb.stock"
        if [[ -f "$quiet_dtb" ]]; then
            log "make_boot_fat: installing quiet-fan DTB (stock kept as .dtb.stock)"
            sha256sum "$quiet_dtb"
            mcopy -o -i "$boot" "$quiet_dtb" "::/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb"
        else
            log "make_boot_fat: WARNING quiet DTB missing: $quiet_dtb (stock installed as main DTB)"
            mcopy -o -i "$boot" "$dtb_src" "::/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb"
        fi
    else
        log "make_boot_fat: WARNING dtb missing: $dtb_src"
    fi
    # abl/ (duolinux flash/restore scripts) is deliberately NOT copied: OpenABL is
    # already installed and those scripts must not be run by accident.

    # Common kernel cmdline; verbose variant bumps loglevel and enables debug.
    local base_opts='console=tty0 root=LABEL=STORAGE rw rootwait panic=30 video=efifb:off gpt clk_ignore_unused rdinit=/duo-init boot=LABEL=ROCKNIX disk=LABEL=STORAGE allow_mismatched_32bit_el0 drm.edid_firmware=DP-1:edid/bottom-screen.bin'
    local quiet_opts='quiet splash logo.nologo loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0'
    # NOTE: do NOT switch the default entry to console=ttynull — plymouthd
    # segfaulted in strcmp from main at daemonize with it on the test card
    # (2026-12-11; 3/3 tty0 boots fine). Console text flashes are handled
    # by duo-init silence (no console/kmsg writes) instead; kernel lines
    # can still replay briefly before Plymouth on slow boots.
    local default_opts="$base_opts $quiet_opts"
    local verbose_opts="$base_opts loglevel=7 systemd.show_status=1 ignore_loglevel systemd.log_level=debug systemd.log_target=console"

    # Compose all text files in a temp dir (LF endings enforced below).
    local tmpd; tmpd="$(mktemp -d)"

    printf 'timeout 1\ndefault alarm-duolite.conf\n' > "$tmpd/loader.conf"
    local kver=""
    kver="$("$SCRIPT_DIR/detect-kver.sh" "$WORK/ref-root/lib/modules" || "$SCRIPT_DIR/detect-kver.sh" "$WORK/ref-root/usr/lib/modules" || true)"
    [[ -n "$kver" ]] || kver="7.2.11-nf"

    cat > "$tmpd/alarm-duolite.conf" <<EOF
title      Arch Linux ARM (Duo Lite, duolinux $kver kernel)
linux      /KERNEL
initrd     /initrd.img
devicetree /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
options    $default_opts
EOF

    cat > "$tmpd/alarm-duolite-verbose.conf" <<EOF
title      Arch Linux ARM (Duo Lite, duolinux $kver kernel) (verbose, no splash)
linux      /KERNEL
initrd     /initrd.img
devicetree /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
options    $verbose_opts
EOF

    cat > "$tmpd/extlinux.conf" <<EOF
DEFAULT alarm
TIMEOUT 5
LABEL alarm
  LINUX /KERNEL
  FDT /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
  INITRD /initrd.img
  APPEND $default_opts
EOF

    cat > "$tmpd/README-DUOLITE.txt" <<EOF
Retro Pocket Duo Lite — Arch Linux ARM boot media
=================================================
KERNEL                      duolinux $kver kernel (from ref image p1)
initrd.img                  initramfs (from ref image p1)
dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb   device tree
loader/loader.conf          systemd-boot config
loader/entries/*.conf       systemd-boot boot entries
extlinux/extlinux.conf      extlinux / u-boot config (same kernel/dtb)

Root filesystem: ext4 on the partition labelled STORAGE (p2).
Everything in this FAT partition was produced by build-alarm-duolite.sh.
EOF

    # Force LF line endings on generated text files.
    local f
    for f in "$tmpd"/*; do
        [[ -f "$f" ]] && sed -i 's/\r$//' "$f"
    done

    mcopy -o -i "$boot" "$tmpd/loader.conf"                ::/loader/loader.conf
    mcopy -o -i "$boot" "$tmpd/alarm-duolite.conf"         ::/loader/entries/alarm-duolite.conf
    mcopy -o -i "$boot" "$tmpd/alarm-duolite-verbose.conf" ::/loader/entries/alarm-duolite-verbose.conf
    mcopy -o -i "$boot" "$tmpd/extlinux.conf"              ::/extlinux/extlinux.conf
    mcopy -o -i "$boot" "$tmpd/README-DUOLITE.txt"         ::/README-DUOLITE.txt
    rm -rf "$tmpd"

    log "make_boot_fat: done"
}

# ---------------------------------------------------------------- assemble ---
# dd boot.vfat → p1 offset, rootfs.ext4 → p2 offset inside OUT_IMG.
# Assumes make_disk and make_boot_fat already produced those payload files.
assemble() {
    local boot="$WORK/boot.vfat"
    local rootfs="$WORK/rootfs.ext4"
    guard_path "$OUT_IMG"; guard_path "$boot"; guard_path "$rootfs"
    [[ -f "$OUT_IMG" ]] || { log "assemble: missing $OUT_IMG (run make_disk)"; exit 1; }
    [[ -f "$boot"    ]] || { log "assemble: missing $boot (run make_boot_fat)"; exit 1; }
    [[ -f "$rootfs"  ]] || { log "assemble: missing $rootfs"; exit 1; }

    local p1_off=$(( P1_START * SEC ))
    local p2_off=$(( P2_START * SEC ))
    local rsz; rsz=$(stat -c %s "$rootfs")
    [[ "$rsz" == $(( (P2_LAST - P2_START + 1) * SEC )) ]] || { log "assemble: rootfs size mismatch"; exit 1; }

    log "assemble: dd boot.vfat → $OUT_IMG @ $p1_off"
    dd if="$boot"   of="$OUT_IMG" bs=4M conv=notrunc,sparse oflag=seek_bytes \
       seek="$p1_off" status=none

    log "assemble: dd rootfs.ext4 → $OUT_IMG @ $p2_off"
    dd if="$rootfs" of="$OUT_IMG" bs=4M conv=notrunc,sparse oflag=seek_bytes \
       seek="$p2_off" status=none

    log "assemble: sgdisk -v"
    sgdisk -v "$OUT_IMG"
    log "assemble: done"
}

# ----------------------------------------------------------------- outputs ---
# Produce .bmap, .xz, and SHA256SUMS; print final sizes.
outputs() {
    guard_path "$OUT_IMG"
    log "outputs: bmaptool create"
    bmaptool create -o "$OUT_IMG.bmap" "$OUT_IMG"

    log "outputs: xz -T0 -6 -k -f"
    xz -T0 -6 -k -f "$OUT_IMG"

    log "outputs: SHA256SUMS"
    ( cd "$WORK" && sha256sum "$(basename "$OUT_IMG")" \
                                "$(basename "$OUT_IMG").xz" \
                                "$(basename "$OUT_IMG").bmap" > SHA256SUMS )

    log "outputs: sizes"
    ls -lh "$OUT_IMG" "$OUT_IMG.xz" "$OUT_IMG.bmap" "$WORK/SHA256SUMS"
    log "outputs: done"
}

# ============================================================ rootfs ===
build_rootfs() {
    local ROOT="$WORK/mnt-root"
    local ROOTFS_IMG="$WORK/rootfs.ext4"
    local REF="$WORK/ref-root"
    local KVER="$("$SCRIPT_DIR/detect-kver.sh" "$REF/lib/modules" || "$SCRIPT_DIR/detect-kver.sh" "$REF/usr/lib/modules" || echo "7.2.11-nf")"

    mkdir -p "$WORK"
    guard_path "$ROOTFS_IMG"

    log "Computing p2 geometry from target image $OUT_IMG"
    local p2_first=$P2_START p2_last=$P2_LAST
    if [ -z "${p2_first:-}" ] || [ -z "${p2_last:-}" ]; then
        log "ERROR: could not determine p2 geometry from $DUO_IMG"
        return 1
    fi
    local sectors=$(( p2_last - p2_first + 1 ))
    local bytes=$(( sectors * 512 ))
    log "p2: first=$p2_first last=$p2_last sectors=$sectors bytes=$bytes"

    log "Creating sparse ext4 rootfs image $ROOTFS_IMG ($bytes bytes)"
    rm -f "$ROOTFS_IMG"
    truncate -s "$bytes" "$ROOTFS_IMG"
    mkfs.ext4 -F -L STORAGE -O ^metadata_csum_seed "$ROOTFS_IMG"

    local loopdev
    loopdev=$(safe_losetup "$ROOTFS_IMG")
    LOOPDEVS+=("$loopdev")
    log "Attached loop device: $loopdev"

    mkdir -p "$ROOT"
    sudo mount "$loopdev" "$ROOT"
    MOUNTS+=("$ROOT")

    log "Extracting ALARM tarball into $ROOT"
    sudo bsdtar -xpf "$ALARM_TGZ" -C "$ROOT"

    log "Preparing resolv.conf"
    local orig_resolv=""
    if [ -L "$ROOT/etc/resolv.conf" ]; then
        orig_resolv=$(readlink "$ROOT/etc/resolv.conf" || true)
    fi
    sudo rm -f "$ROOT/etc/resolv.conf"
    sudo cp /etc/resolv.conf "$ROOT/etc/resolv.conf"

    log "Preparing pacman mirrorlist"
    sudo cp "$ROOT/etc/pacman.d/mirrorlist" "$ROOT/etc/pacman.d/mirrorlist.orig"
    {
        echo "Server = $MIRROR_BUILD"
        sudo cat "$ROOT/etc/pacman.d/mirrorlist.orig"
    } | sudo tee "$ROOT/etc/pacman.d/mirrorlist" >/dev/null

    log "Copying kernel modules $KVER from ref-root"
    sudo mkdir -p "$ROOT/usr/lib/modules"
    if [ -d "$REF/lib/modules/$KVER" ]; then
        sudo cp -a --no-preserve=ownership "$REF/lib/modules/$KVER" "$ROOT/usr/lib/modules/"
    elif [ -d "$REF/usr/lib/modules/$KVER" ]; then
        sudo cp -a --no-preserve=ownership "$REF/usr/lib/modules/$KVER" "$ROOT/usr/lib/modules/"
    else
        log "WARN: modules $KVER not found in ref-root"
    fi

    log "Copying firmware to updates/ (priority over pacman)"
    if [ -d "$REF/usr/lib/firmware" ]; then
        sudo mkdir -p "$ROOT/usr/lib/firmware/updates"
        sudo cp -a --no-preserve=ownership "$REF/usr/lib/firmware/." "$ROOT/usr/lib/firmware/updates/"
    fi

    log "Copying qrtr/rmtfs userspace binaries"
    sudo mkdir -p "$ROOT/usr/local/bin" "$ROOT/usr/local/lib"
    local b src
    for b in qrtr-ns qrtr-cfg qrtr-lookup pd-mapper rmtfs tqftpserv; do
        src=$(find "$REF/usr/bin" "$REF/usr/sbin" "$REF/bin" "$REF/sbin" \
                    "$REF/usr/local/bin" "$REF/usr/local/sbin" \
                    -maxdepth 1 -type f -name "$b" 2>/dev/null | head -n1 || true)
        if [ -n "${src:-}" ]; then
            sudo install -m 0755 "$src" "$ROOT/usr/local/bin/$b"
        else
            log "WARN: binary $b not found in ref-root"
        fi
    done

    local libqrtr
    libqrtr=$(find "$REF/usr/lib" "$REF/lib" "$REF/usr/local/lib" \
                   -maxdepth 2 -type f -name 'libqrtr.so.1.2' 2>/dev/null | head -n1 || true)
    if [ -n "${libqrtr:-}" ]; then
        sudo install -m 0755 "$libqrtr" "$ROOT/usr/local/lib/libqrtr.so.1.2"
        sudo ln -sfn libqrtr.so.1.2 "$ROOT/usr/local/lib/libqrtr.so.1"
    else
        log "WARN: libqrtr.so.1.2 not found in ref-root"
    fi

    sudo mkdir -p "$ROOT/etc/ld.so.conf.d"
    printf '/usr/local/lib\n' | sudo tee "$ROOT/etc/ld.so.conf.d/usr-local.conf" >/dev/null

    log "Copying overlay tree from $OVERLAY"
    if [ -d "$OVERLAY" ]; then
        remove_symlink_conflicts "$OVERLAY" "$ROOT"
        sudo cp -a --no-preserve=ownership "$OVERLAY/." "$ROOT/"
    else
        log "WARN: overlay dir $OVERLAY not found"
    fi

    log "Fixing ownership to root:root on copied content"
    sudo chown -R root:root \
        "$ROOT/usr/lib/modules" \
        "$ROOT/usr/lib/firmware/updates" \
        "$ROOT/usr/local" \
        "$ROOT/etc/ld.so.conf.d" 2>/dev/null || true
    if [ -d "$OVERLAY" ]; then
        ( cd "$OVERLAY" && find . -mindepth 1 -print0 ) | while IFS= read -r -d '' rel; do
            sudo chown -h root:root "$ROOT/${rel#./}"
        done
    fi

    log "Copying user overlay tree from $USER_OVERLAY"
    if [ -d "$USER_OVERLAY" ]; then
        sudo mkdir -p "$ROOT/home/alarm"
        remove_symlink_conflicts "$USER_OVERLAY" "$ROOT/home/alarm"
        sudo cp -a --no-preserve=ownership "$USER_OVERLAY/." "$ROOT/home/alarm/"
        alarm_uid=$(awk -F: '$1=="alarm"{print $3}' "$ROOT/etc/passwd")
        alarm_gid=$(awk -F: '$1=="alarm"{print $4}' "$ROOT/etc/passwd")
        sudo chown -R "${alarm_uid:-1000}:${alarm_gid:-1000}" "$ROOT/home/alarm"
        sudo chmod 0755 "$ROOT/home/alarm"
    else
        log "WARN: user overlay dir $USER_OVERLAY not found"
    fi

    # Pristine user-overlay copy for duo-provision-owner rendering (Phase 3).
    if [ -d "$USER_OVERLAY" ]; then
        sudo mkdir -p "$ROOT/usr/local/share/duo-user-overlay"
        sudo cp -a "$USER_OVERLAY/." "$ROOT/usr/local/share/duo-user-overlay/"
    fi

    log "Installing duodeck/duopad binaries from $WORK (build or copy from live device first)"
    for b in duodeck duopad; do
        if [ -f "$WORK/$b" ]; then
            sudo install -m 0755 "$WORK/$b" "$ROOT/home/alarm/.local/bin/$b"
            sudo chown "${alarm_uid:-1000}:${alarm_gid:-1000}" "$ROOT/home/alarm/.local/bin/$b"
        else
            log "WARN: $WORK/$b missing; bottom-screen keyboard/pad will not work until installed"
        fi
    done

    if [ -f "$WORK/authorized_keys" ]; then
        sudo mkdir -p "$ROOT/home/alarm/.ssh"
        sudo install -m 0600 -o "${alarm_uid:-1000}" -g "${alarm_gid:-1000}" "$WORK/authorized_keys" "$ROOT/home/alarm/.ssh/authorized_keys"
        sudo chmod 0700 "$ROOT/home/alarm/.ssh"
        sudo chown "${alarm_uid:-1000}:${alarm_gid:-1000}" "$ROOT/home/alarm/.ssh"
    else
        log "WARN: $WORK/authorized_keys missing; SSH key login unavailable on first boot"
    fi

    log "Enabling selected user units (pin-dsi1, alsa-route; sleep-lock via graphical-session)"
    sudo mkdir -p "$ROOT/home/alarm/.config/systemd/user/default.target.wants" \
        "$ROOT/home/alarm/.config/systemd/user/graphical-session.target.wants"
    for u in duo-pin-dsi1.service duo-alsa-route.service; do
        sudo ln -sf "../$u" "$ROOT/home/alarm/.config/systemd/user/default.target.wants/$u"
    done
    sudo ln -sf ../duo-sleep-lock.service \
        "$ROOT/home/alarm/.config/systemd/user/graphical-session.target.wants/duo-sleep-lock.service"

    log "Running chroot provisioning"
    sudo arch-chroot "$ROOT" /usr/bin/env DUO_KVER="$KVER" /bin/bash -s <<'CHROOT'
set -euxo pipefail

pacman-key --init
pacman-key --populate archlinuxarm

# Remove stock ARM kernel / firmware
pacman -Rdd --noconfirm linux-aarch64 linux-firmware 2>/dev/null || true
mapfile -t fwpkgs < <(pacman -Q 2>/dev/null | awk '/^linux-firmware-/ {print $1}')
if [ "${#fwpkgs[@]}" -gt 0 ]; then
    pacman -Rdd --noconfirm "${fwpkgs[@]}" 2>/dev/null || true
fi

# IgnoreKernel via IgnorePkg (idempotent insert after [options])
if ! grep -q '^IgnorePkg = linux-aarch64 linux-aarch64-headers' /etc/pacman.conf; then
    sed -i '/^\[options\]/a IgnorePkg = linux-aarch64 linux-aarch64-headers' /etc/pacman.conf
fi

pacman -Syu --noconfirm --disable-sandbox

pacman -S --noconfirm --needed --disable-sandbox \
    networkmanager openssh sudo iw wireless-regdb bluez bluez-utils bluez-tools \
    python-gobject \
    cloud-guest-utils e2fsprogs dosfstools exfatprogs parted gptfdisk \
    usbutils htop vim nano less git wget curl rsync man-db bash-completion \
    zram-generator alsa-utils alsa-ucm-conf pipewire wireplumber pipewire-pulse \
    brightnessctl xz zstd libgudev \
    socat xdg-terminal-exec xdg-user-dirs dconf upower plymouth tailscale \
    fcitx5 fcitx5-mozc thunar thunar-volman gvfs

# Locale / TZ / hostname
sed -i 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen
sed -i 's/^#ja_JP.UTF-8 UTF-8/ja_JP.UTF-8 UTF-8/' /etc/locale.gen
locale-gen
echo 'LANG=en_US.UTF-8' > /etc/locale.conf
ln -sf /usr/share/zoneinfo/Asia/Tokyo /etc/localtime
echo duolite > /etc/hostname
cat > /etc/hosts <<EOF
127.0.0.1   localhost
::1         localhost
127.0.1.1   duolite
EOF

# alarm user (keep existing credentials from the ALARM tarball)
if id alarm >/dev/null 2>&1; then
    usermod -aG wheel,video,audio,input alarm
    if getent group network >/dev/null 2>&1; then
        usermod -aG network alarm
    fi
    # No chage -d 0: the Duo has no hardware keyboard, so a forced tty password
    # change dead-ends first boot. The password is set later by provisioning/OSK.
fi
passwd -l root

# sudo for wheel
install -d -m 0750 /etc/sudoers.d
printf '%%wheel ALL=(ALL:ALL) ALL\n' > /etc/sudoers.d/10-wheel
chmod 0440 /etc/sudoers.d/10-wheel
visudo -cf /etc/sudoers.d/10-wheel
sed -i 's|^#includedir /etc/sudoers.d|includedir /etc/sudoers.d|; s|^#@includedir /etc/sudoers.d|@includedir /etc/sudoers.d|' /etc/sudoers
visudo -cf /etc/sudoers

# sshd config comes from the overlay (10-duolite.conf, key-only); no host keys in the image
rm -f /etc/ssh/ssh_host_* 2>/dev/null || true

# Ensure module dependency DB is present for the duo kernel. NB: bare
# `depmod -a` targets the host kernel (uname -r), which does not exist
# in the chroot — always pass the duo kernel version explicitly.
depmod -a "$DUO_KVER"
test -s "/usr/lib/modules/$DUO_KVER/modules.dep"

# Enable services (symlinks only; systemd need not be PID1)
systemctl enable NetworkManager sshd bluetooth systemd-timesyncd tailscaled \
    qrtr-ns pd-mapper rmtfs tqftpserv duo-modem duo-usb-gadget duo-pattern \
    duo-firstboot duo-bottom-detect duo-diag.timer duo-plymouth-hold duo-bottom-bl-on.timer \
    duo-provision-reset duo-debug-mode
systemctl mask plymouth-quit.service plymouth-quit-wait.service 2>/dev/null || true

# Startup lock is on by default (duo-lock-at-start checks this marker).
install -d -m 0755 /var/lib/duo
: > /var/lib/duo/lock-at-start

# Plymouth: default to the bundled omarchy-duo theme (background only until
# stage2 installs the real Omarchy-derived theme; never the stock arch logo)
cat > /etc/plymouth/plymouthd.conf <<'EOF'
[Daemon]
Theme=omarchy-duo
EOF
systemctl disable systemd-networkd systemd-networkd.socket 2>/dev/null || true
systemctl mask systemd-networkd-wait-online 2>/dev/null || true

# dconf system defaults: keyfiles ship in overlay etc/dconf/db/local.d
# (currently Duo-tuned GTK text scaling 1.5x). Compile them into the
# system databases so fresh installs pick them up. Per-user gsettings
# values still override these defaults.
dconf update

ldconfig

# Clear caches and identity
pacman -Scc --noconfirm || true
: > /etc/machine-id
rm -rf /var/log/journal/* /root/.bash_history /tmp/* 2>/dev/null || true

exit 0
CHROOT

    log "Writing final pacman mirrorlist"
    {
        printf 'Server = https://tw.mirror.archlinuxarm.org/$arch/$repo\n'
        printf 'Server = https://fl.us.mirror.archlinuxarm.org/$arch/$repo\n'
        sudo cat "$ROOT/etc/pacman.d/mirrorlist.orig"
    } | sudo tee "$ROOT/etc/pacman.d/mirrorlist" >/dev/null
    sudo rm -f "$ROOT/etc/pacman.d/mirrorlist.orig"

    log "Restoring resolv.conf"
    if [ -n "${orig_resolv:-}" ]; then
        sudo rm -f "$ROOT/etc/resolv.conf"
        sudo ln -sfn "$orig_resolv" "$ROOT/etc/resolv.conf"
    fi

    log "Writing /etc/fstab"
    sudo tee "$ROOT/etc/fstab" >/dev/null <<'EOF'
LABEL=STORAGE / ext4 rw,relatime 0 1
LABEL=ROCKNIX /boot vfat rw,relatime,fmask=0077,dmask=0077,nofail,x-systemd.device-timeout=30s 0 2
EOF

    log "Resetting /boot to an empty directory"
    sudo rm -rf "$ROOT/boot"
    sudo mkdir -p "$ROOT/boot"

    log "Writing rootfs manifest"
    sudo arch-chroot "$ROOT" pacman -Q | sudo tee "$WORK/rootfs-manifest.txt" >/dev/null

    log "Unmounting $ROOT"
    sudo umount "$ROOT" || true
    local x newm=()
    for x in "${MOUNTS[@]}"; do [ "$x" = "$ROOT" ] || newm+=("$x"); done
    MOUNTS=("${newm[@]}")

    log "Detaching loop $loopdev"
    sudo losetup -d "$loopdev" || true
    local newl=()
    for x in "${LOOPDEVS[@]}"; do [ "$x" = "$loopdev" ] || newl+=("$x"); done
    LOOPDEVS=("${newl[@]}")

    log "Running e2fsck -fy (errors will be fixed; keep full size)"
    sudo e2fsck -fy "$ROOTFS_IMG" || true

    log "Rootfs build complete: $ROOTFS_IMG"
}

# -------------------------------------------------------------------- main ---
main() {
    log "=== build start (WORK=$WORK)"
    preflight
    extract_ref
    make_disk
    build_rootfs
    make_boot_fat
    assemble
    outputs
    log "=== build finished"
}
main "$@"
