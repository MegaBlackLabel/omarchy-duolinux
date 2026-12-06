# Duo Lite: ALARM + duolinux kernel + Omarchy (plan, 2026-12-04 JST)

## 1. duolinux (testyfishy) findings
- Release v0.1.0 (2026-12-03 02:04 JST, pre-release): `duolinux-v0.1.0-duol-sd.img.xz` (split in 2 parts), 13,088,325,632 B raw.
- Kernel 7.2.11-nf #12 (ROCKNIX SM6115 base + kernel/patches/7.2.11, config from ROCKNIX linux.aarch64.conf). 7.3.5-nf on hold (audio DMA stall).
- DTB `sm6125-retroid-pocket-duo-lite.dtb` (compatible retroidpocket,duolite / qcom,sm6125).
- Rootfs Debian 13 arm64, KDE Plasma 6 Wayland (+ DuoStack apps), Mesa 25.0.7 in /opt/mesa-a610.
- Layout: GPT p1 FAT32 512 MiB `ROCKNIX` (KERNEL, initrd.img busybox /duo-init -> LABEL=STORAGE, dtbs/qcom/*.dtb, loader/entries/duolinux.conf (no devicetree line), extlinux/extlinux.conf, abl/), p2 ext4 `STORAGE`.
- Firmware (379 MB) in /usr/lib/firmware incl. ath10k/WCN3990/hw1.0/retroid-duolite, qcom/sm6125/{adsp,modem,a610_zap,aw883xx_acf}, edid/bottom-screen.bin.
- Wi-Fi needs qrtr-ns, pd-mapper, rmtfs, tqftpserv (hand-built binaries + libqrtr.so.1.2) and duo-modem (start remoteproc0, modprobe ath10k_snoc).
- Bottom panel DP-1 needs `echo detect > /sys/class/drm/card0-DP-1/status` (duo-bottom-detect) and EDID override `drm.edid_firmware=DP-1:edid/bottom-screen.bin`.
- Touch: "Himax Touchscreen" -> DSI-1 (top), "generic ft5x06 (a0)" -> DP-1 (bottom).
- Status per their STATE.md (measured): both panels + touch, GPU (FD610 GL/GLES, Turnip Vulkan), Wi-Fi 5 GHz, BT, speakers/mic (patches 0080/0081 + PipeWire config), battery/charge limit, lid suspend, fan, Venus HW video: work. Open: IMU absent, RTC stuck (userspace clock restore), 3.5 mm jack untested, rumble/USB-PD untested. OSK: own C++ duo-kbd (wvkbd removed).

## 2. Omarchy on aarch64
- Omarchy 4.5+ has official aarch64: ISO + repo `https://pkgs.omarchy.org/stable/aarch64` (omarchy 4.5.0-3, hyprland 0.56.2, walker, ghostty, omarchy-chromium-bin, mise-bin ...), ALARM core/extra/alarm via arm-stable-mirror.omarchy.org.
- `omarchy` pkg depends on no kernel/bootloader -> ALARM + duolinux kernel + [omarchy] repo works. The ISO is not usable (linux-omarchy has no Duo Lite DTS).
- ALARM has: hyprland, hyprlock, hypridle, xdg-desktop-portal-hyprland, waybar, mako, uwsm, squeekboard, chromium, impala, iwd, wiremix. Not in ALARM: walker, ghostty, wvkbd, mise, qrtr/rmtfs/tqftpserv/pd-mapper (walker/ghostty come from [omarchy]).
- RISK: `omarchy-hw-platform` returns aarch64-qualcomm when DT says qcom,* AND /sys/firmware/efi exists. OpenABL boots via EFI stub, so the Duo Lite likely has /sys/firmware/efi -> Snapdragon-laptop path (Limine/UKI/Windows firmware). Image manifests are retired at first boot, so no persistent override exists. Mitigation: scripts/omarchy-stage2-duolite.sh patches the detector (pacman hook keeps it patched), verifies it prints `aarch64`, forbids linux-omarchy/limine/omarchy-boot-*.
- Hyprland monitors (start point, from duolinux kscreen: DSI-1 logical 1200x675, DP-1 800x600 at scale 1.6):
  `monitor = DSI-1, preferred, 0x0, 1.6, transform, 3` / `monitor = DP-1, preferred, 0x675, 1.6`; map touch per device name to output; OSK as layer surface pinned to DP-1.
- OSK candidates: slatekbd (layer-shell + virtual-keyboard + input-method-v2, Hyprland lock/login support), squeekboard (ALARM), wvkbd (build), duolinux duo-kbd (C++20, haptics), earlier preference: own GPUI OSK. Japanese: Meltype is an IME (fcitx5/IBus + Mozc), complements an OSK; "mozkey" not identified.

## 3. Stage B image (built)
ALARM aarch64 (2026-08-05 tarball, upgraded 2026-12-04) without linux-aarch64/linux-firmware, + duolinux KERNEL/initrd/DTB, modules 7.2.11-nf, firmware in /usr/lib/firmware/updates, qrtr stack in /usr/local, NetworkManager, sshd (USB gadget 10.55.0.1 only), bluez, pipewire, zram-generator, duo-firstboot (growpart), duo-diag (report to ROCKNIX:/duo-diag/latest.txt).
Login as user `alarm` (password change is forced on first login); root is locked. Do not record default or live passwords in the repo. Hostname duolite, TZ Asia/Tokyo.
Build: `scripts/build-alarm-duolite.sh` (loop devices only on files under /workspace/duolite-sd, guard_path + safe_losetup backing-file check).
