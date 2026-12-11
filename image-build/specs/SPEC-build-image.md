Write ONE bash script `build-alarm-duolite.sh` (bash, `set -euo pipefail`, run as a normal user that has passwordless sudo; use `sudo` explicitly for privileged commands). Output ONLY the script in one ```bash block, no explanation.

Host: Debian 13 x86_64 container. NO udev (loop partition nodes like /dev/loop0p1 do NOT appear), NO vfat kernel module (cannot mount FAT!), ext4 loop mounts work, qemu-aarch64 binfmt with F flag is registered (aarch64 chroot works directly), no systemd as PID1. Tools available: sgdisk, mkfs.ext4 (e2fsprogs), mkfs.vfat, mtools (mcopy/mmd), bsdtar, xz, zstd, losetup, arch-chroot (arch-install-scripts), bmaptool.

Inputs (variables at top, overridable by env):
- WORK=/workspace/duolite-sd/work
- ALARM_TGZ=/workspace/duolite-sd/downloads/ArchLinuxARM-aarch64-latest.tar.gz
- DUO_IMG=/workspace/duolite-sd/downloads/duolinux-v0.1.0-duol-sd.img (reference image, READ-ONLY, never modify). GPT: p1 start sector 2048, 1048576 sectors, FAT "ROCKNIX". p2 start 1050624, end 25561087 (inclusive), ext4 "STORAGE".
- OVERLAY=/workspace/duolite-sd/overlay (a directory tree I provide; copy it verbatim into the rootfs with `cp -a --no-preserve=ownership` then fix ownership to root:root)
- OUT_IMG=$WORK/alarm-duolite-sd.img, IMG_SIZE_MIB=8192
- MIRROR_BUILD="https://fl.us.mirror.archlinuxarm.org/\$arch/\$repo" (plain http is blocked on this host)

Steps:
1. Preflight: check every tool exists, check qemu-aarch64 binfmt registered (/proc/sys/fs/binfmt_misc/qemu-aarch64 contains "enabled"), check inputs exist, refuse to run if OUT_IMG exists unless FORCE=1. Install `trap cleanup EXIT` that unmounts everything it mounted (in reverse order, lazily if needed) and detaches loop devices it created. Never touch any /dev/sd* or /dev/mmcblk* device — all writes go to files under $WORK only.
2. Extract from the reference image (read-only):
   - p1 FAT: `dd` the 512 MiB region into $WORK/ref-p1.vfat, then use `mcopy -s -i` (with MTOOLS_SKIP_CHECK=1) to copy KERNEL, initrd.img, dtbs/ (recursive) and abl/ (recursive) into $WORK/ref-boot/.
   - p2 ext4: mount read-only (`-o ro,noload,loop,offset=...,sizelimit=...`) at $WORK/mnt-ref. Copy (sudo cp -a) into $WORK/ref-root/: lib/modules/7.2.11-nf (note /lib may be a symlink to usr/lib; resolve with the real path), usr/lib/firmware (whole tree), usr/bin/{pd-mapper,qrtr-ns,qrtr-cfg,qrtr-lookup,rmtfs,tqftpserv}, usr/lib/libqrtr.so.1.2 and symlink libqrtr.so.1, etc/NetworkManager/conf.d/99-usb0.conf if present. Unmount it.
   - Skip this step if $WORK/ref-boot/KERNEL and $WORK/ref-root/usr already exist (cache).
3. Create sparse OUT_IMG (truncate) of IMG_SIZE_MIB. Partition with sgdisk: p1 2048..+512MiB type 0700 (Microsoft basic data) name "ROCKNIX"; p2 rest type 8300 name "STORAGE". Also print table.
4. Rootfs: create a separate sparse file $WORK/rootfs.ext4 sized exactly to p2 (compute from sgdisk partition info: `sgdisk -i 2` first/last sector), `mkfs.ext4 -F -L STORAGE -O ^metadata_csum_seed` (keep defaults otherwise), mount via loop at $WORK/mnt-root.
   - `sudo bsdtar -xpf $ALARM_TGZ -C $WORK/mnt-root`
   - Bind-mount for chroot: use `arch-chroot` (it handles proc/sys/dev). Before chroot, replace $WORK/mnt-root/etc/resolv.conf with a regular file copy of host /etc/resolv.conf (remove symlink first), restore to a symlink to /run/systemd/resolve/stub-resolv.conf at the end ONLY if it was originally that symlink, else leave a regular empty file? -> simply: remember original (readlink), restore it at end.
   - Save original /etc/pacman.d/mirrorlist to mirrorlist.orig; write a mirrorlist with "Server = $MIRROR_BUILD" first, then the original contents. At the end restore: write final mirrorlist = lines "Server = https://tw.mirror.archlinuxarm.org/\$arch/\$repo", "Server = https://fl.us.mirror.archlinuxarm.org/\$arch/\$repo", then original file.
   - In chroot (one heredoc script passed to `sudo arch-chroot $WORK/mnt-root /bin/bash -s`, with `set -euxo pipefail` inside):
     * pacman-key --init; pacman-key --populate archlinuxarm
     * pacman -Rdd --noconfirm linux-aarch64 linux-firmware 2>/dev/null || true  (also remove any package named linux-firmware-* that is installed; ignore errors)
     * add to /etc/pacman.conf under [options]: `IgnorePkg = linux-aarch64 linux-aarch64-headers` (use sed to insert after the `[options]` line; idempotent)
     * pacman -Syu --noconfirm
     * pacman -S --noconfirm --needed networkmanager openssh sudo iw wireless-regdb bluez bluez-utils cloud-guest-utils e2fsprogs dosfstools exfatprogs parted gptfdisk usbutils htop vim nano less git wget curl rsync man-db bash-completion zram-generator alsa-utils alsa-ucm-conf pipewire wireplumber pipewire-pulse brightnessctl xz zstd libgudev
     * locale: enable en_US.UTF-8 and ja_JP.UTF-8 in /etc/locale.gen, locale-gen, /etc/locale.conf LANG=en_US.UTF-8; ln -sf /usr/share/zoneinfo/Asia/Tokyo /etc/localtime; echo duolite > /etc/hostname; /etc/hosts with 127.0.1.1 duolite
     * User: keep the ALARM tarball's `alarm` account, run `chage -d 0 alarm` (force a password change at first login), and add alarm to groups wheel,video,audio,input,network (if it exists). Lock root: `passwd -l root`. Do not record default or live passwords in the repo. sudoers: /etc/sudoers.d/10-wheel containing `%wheel ALL=(ALL:ALL) ALL`, mode 0440, validate with visudo -cf.
     * sshd: /etc/ssh/sshd_config.d/10-duolite.conf: `PermitRootLogin no`, `PasswordAuthentication yes`, `KbdInteractiveAuthentication yes`. Do NOT generate host keys in the image (remove /etc/ssh/ssh_host_* if any); sshd-keygen happens at boot via the overlay unit.
     * depmod -a 7.2.11-nf
     * systemctl enable NetworkManager sshd bluetooth systemd-timesyncd qrtr-ns pd-mapper rmtfs tqftpserv duo-modem duo-usb-gadget duo-firstboot duo-sshkeys ; systemctl disable systemd-networkd systemd-networkd.socket 2>/dev/null || true ; and `systemctl mask systemd-networkd-wait-online` ignoring errors.
     * ldconfig
     * clear caches: pacman -Scc --noconfirm; rm -f /etc/machine-id && touch /etc/machine-id? -> use `: > /etc/machine-id` (empty file = first boot), rm -rf /var/log/journal/* /root/.bash_history /tmp/*
   - Before the chroot script, outside chroot: copy $WORK/ref-root/lib/modules/7.2.11-nf -> $ROOT/usr/lib/modules/7.2.11-nf ; copy $WORK/ref-root/usr/lib/firmware/* -> $ROOT/usr/lib/firmware/updates/ (so it has priority and no pacman conflicts; create dir); copy the six qrtr/rmtfs binaries into $ROOT/usr/local/bin and libqrtr.so.1.2 + libqrtr.so.1 symlink into $ROOT/usr/local/lib, plus write $ROOT/etc/ld.so.conf.d/usr-local.conf containing /usr/local/lib; copy OVERLAY tree; chown -R root:root on copied stuff.
   - After chroot: write $ROOT/etc/fstab with:
       LABEL=STORAGE / ext4 rw,relatime 0 1
      LABEL=ROCKNIX /boot vfat rw,relatime,fmask=0077,dmask=0077,nofail,x-systemd.device-timeout=30s 0 2  (30s: coldplug on this SD needs ~8s before the by-label symlink exists; 10s timed out and delayed Plymouth splash paint)
     and make sure $ROOT/boot is an empty dir (remove leftovers from ALARM tarball like Image, initramfs, dtbs: `rm -rf $ROOT/boot/*`).
   - Write $WORK/rootfs-manifest.txt: output of `pacman -Q` from chroot (use `sudo arch-chroot ... pacman -Q`) before unmount.
   - Unmount, `e2fsck -fy` then `resize2fs -M`? NO - keep full size. Just `e2fsck -fy` (ignore exit code 1).
5. Boot FAT: create $WORK/boot.vfat sized exactly to p1, `mkfs.vfat -F 32 -n ROCKNIX`. Using mtools (`mmd`, `mcopy -o`) put:
   /KERNEL, /initrd.img, /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb (from ref-boot), /abl/ (from ref-boot, recursive),
   /loader/loader.conf  ->  "timeout 5\ndefault alarm-duolite.conf\n"
   /loader/entries/alarm-duolite.conf -> 
     title      Arch Linux ARM (Duo Lite, duolinux 7.2.11-nf kernel)
     linux      /KERNEL
     initrd     /initrd.img
     devicetree /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb
     options    console=tty0 root=LABEL=STORAGE rw rootwait loglevel=4 panic=30 video=efifb:off gpt clk_ignore_unused rdinit=/duo-init boot=LABEL=ROCKNIX disk=LABEL=STORAGE allow_mismatched_32bit_el0 systemd.show_status=1 drm.edid_firmware=DP-1:edid/bottom-screen.bin
   /loader/entries/alarm-duolite-verbose.conf -> same but title suffix " (verbose, no splash)" and loglevel=7 and additionally `ignore_loglevel systemd.log_level=debug systemd.log_target=console`
   /extlinux/extlinux.conf -> DEFAULT/LABEL with same KERNEL/FDT/INITRD/APPEND as the normal entry (format exactly like:
     DEFAULT alarm\nTIMEOUT 5\nLABEL alarm\n  LINUX /KERNEL\n  FDT /dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb\n  INITRD /initrd.img\n  APPEND <options>\n)
   /README-DUOLITE.txt (short text explaining files; generated by the script).
   All text files with LF endings.
6. Assemble: `dd conv=notrunc,sparse bs=4M` boot.vfat into OUT_IMG at offset of p1 (seek in bytes via `oflag=seek_bytes`), and rootfs.ext4 at p2 offset. Verify with `sgdisk -v`.
7. Outputs: `bmaptool create -o $OUT_IMG.bmap $OUT_IMG`; `xz -T0 -6 -k -f $OUT_IMG` -> $OUT_IMG.xz; `sha256sum` of .img, .img.xz, .bmap into $WORK/SHA256SUMS (use basenames, cd into $WORK). Print sizes.
Log each step with a timestamped `log()` function to stdout and to $WORK/build.log (use `exec > >(tee -a ...) 2>&1`).
Keep the script readable, ~250-350 lines, with comments. Use `sudo` for: losetup/mount/umount/cp of root-owned files/arch-chroot/bsdtar/chown/tee into root-owned paths/e2fsck/mkfs on loop. Remember the FAT image and rootfs.ext4 are plain files owned by the user, so mkfs.vfat/mtools/mkfs.ext4 on them need no sudo (mkfs.ext4 -F on a file is fine), but mounting needs sudo `mount -o loop`.
