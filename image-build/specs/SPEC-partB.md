Write ONE bash script `build-alarm-duolite.sh` (bash, `set -euo pipefail`, run as a normal user that has passwordless sudo; use `sudo` explicitly for privileged commands). Output ONLY the script in one ```bash block, no explanation.

Host: Debian 13 x86_64 container. NO udev (loop partition nodes like /dev/loop0p1 do NOT appear), NO vfat kernel module (cannot mount FAT!), ext4 loop mounts work, qemu-aarch64 binfmt with F flag is registered (aarch64 chroot works directly), no systemd as PID1. Tools available: sgdisk, mkfs.ext4 (e2fsprogs), mkfs.vfat, mtools (mcopy/mmd), bsdtar, xz, zstd, losetup, arch-chroot (arch-install-scripts), bmaptool.

Inputs (variables at top, overridable by env):
- WORK=/workspace/duolite-sd/work
- ALARM_TGZ=/workspace/duolite-sd/downloads/ArchLinuxARM-aarch64-latest.tar.gz
- DUO_IMG=/workspace/duolite-sd/downloads/duolinux-v0.1.0-duol-sd.img (reference image, READ-ONLY, never modify). GPT: p1 start sector 2048, 1048576 sectors, FAT "ROCKNIX". p2 start 1050624, end 25561087 (inclusive), ext4 "STORAGE".
- OVERLAY=/workspace/duolite-sd/overlay (a directory tree I provide; copy it verbatim into the rootfs with `cp -a --no-preserve=ownership` then fix ownership to root:root)
- OUT_IMG=$WORK/alarm-duolite-sd.img, IMG_SIZE_MIB=8192
- MIRROR_BUILD="https://fl.us.mirror.archlinuxarm.org/\$arch/\$repo" (plain http is blocked on this host)


Write ONLY a bash function `build_rootfs` (plus helpers it needs) implementing step 4 below. Assume functions log(), guard_path(), and variables WORK, ALARM_TGZ, OVERLAY, MIRROR_BUILD, and arrays MOUNTS/LOOPS (append mounted paths / loop devices so an existing cleanup trap handles them) already exist. Assume $WORK/ref-root/ exists as extracted. Start rootfs loop with `losetup --find --show` on $WORK/rootfs.ext4 after guard_path. Output one ```bash block.
Step:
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
