# Quiet boot (Omarchy Plymouth splash)

Hide the kernel log and systemd `[ OK ]` lines after OpenABL, and keep the
Omarchy Plymouth logo on the top screen until Hyprland has the display.

OpenABL itself is out of scope (handled separately). This does not touch ABL
or the eMMC (`mmcblk1`).

## Why not a stock mkinitcpio Plymouth image

The SD boot path is a duolinux initramfs, not an Arch preset:

- Kernel and initrd are `/boot/KERNEL` and `/boot/initrd.img` on the FAT
  partition (`mmcblk0p1`, label `ROCKNIX`, mounted at `/boot`).
- The cmdline uses `rdinit=/duo-init`. `/duo-init` is a busybox script that
  mounts `LABEL=STORAGE`, optionally applies `/boot/duolinux-overlay`, and
  `switch_root`s to systemd. Replacing `initrd.img` with a generic mkinitcpio
  image would drop that path.
- `msm` and the Duo panel drivers (`panel-hx83112a`, `panel-bm5460bb1`,
  `panel-gh7005`, `panel-td4310`, `panel-retroid-duolite-bottom`) are
  built into the 7.2.11-nf kernel. `panel-simple` is a module but is not
  required for these panels.
- Plymouth 26.134.222-3 and the Omarchy theme were already installed
  (`plymouth-set-default-theme` → `omarchy`). `plymouth-start.service` already
  succeeded on previous boots. The visible `[ OK ]` lines came from
  `loglevel=4` and `systemd.show_status=1`, and the splash quit after ~2s
  because `plymouth-quit.service` runs `Before=multi-user.target`.

## What changed (2026-12-05, JST)

1. Kernel cmdline on the default BLS entry
   (`/boot/loader/entries/alarm-duolite.conf`) and
   `/boot/extlinux/extlinux.conf`:

   `quiet splash loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0`

   Required parameters (`rdinit=/duo-init`, `root=LABEL=STORAGE`,
   `drm.edid_firmware=DP-1:edid/bottom-screen.bin`, etc.) are unchanged.
   The verbose entry (`alarm-duolite-verbose.conf`) is left alone as a
   recovery boot (OpenABL / a temporary BLS edit can select it).

2. Custom initrd: `/duo-init` stays silent when `quiet` is on the cmdline
   (no tty1 attach, no console or `/dev/kmsg` status lines). It still
   appends the same lines to `/boot/duo-boot.log`. Mount and `switch_root`
   logic is unchanged. Scripts are in `scripts/quiet-boot/`.

3. `/usr/local/sbin/duo-plymouth-hold` plus
   `duo-plymouth-hold.service` (WantedBy=multi-user.target). It waits until
   a Hyprland/Wayland socket exists (or 45s), then runs `plymouth quit`.
   The stock `plymouth-quit.service` and `plymouth-quit-wait.service` are
   **masked**. Those units are `Before=multi-user.target`, and
   `getty@tty1` has `After=plymouth-quit-wait.service`. Waiting on them
   for Hyprland deadlocks: Hyprland is started by getty autologin +
   `uwsm start hyprland.desktop`, so the splash would time out and only
   then would getty start. Omarchy's `omarchy-splash-hold.service` is not
   used; it `BindsTo=display-manager.service`, and this machine has no
   display manager.

`/boot/loader/loader.conf` still has `timeout 5`. If OpenABL shows a text
menu for those 5 seconds, that is an OpenABL-side change.

## Backups (2026-12-05 23:26 JST)

On the FAT partition (`/boot`):

| file | sha256 (original `.bak-quietboot`) | sha256 (live after change) |
| --- | --- | --- |
| `loader/entries/alarm-duolite.conf` | `b382adec92b1be39dce7697628a6e6a968ddfbf48a9fcb6d1d6def958a426ab0` | `52c5bbe86f79532f53857cde4f970e1177c3694f20b3658da328aa925a4b9a35` |
| `extlinux/extlinux.conf` | `d60b647b2a8c17b68704528504124cb9f071dd766196d00f7b3e9bd9f6549b2e` | `924cd2f92ad1529281fe9055c1891e5a79e383e1a5652c37c9fdc7aad805c758` |
| `initrd.img` | `48376d039cc001f4b1aa6ab3b5a1683aacfe876301668c71543d63ca730cb69c` | `781159d1327cdbe1e78d08093deba519bfd9efb934cdb3f5aebf555cc63b0d48` |

The same originals (and the new files under `after/`) are also in
`/var/backups/omarchy-duolite/quietboot-20261205-232657/` on the rootfs.
The DTB was not modified
(`3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0`
`/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb`).

## Rollback

If the device does not come back over SSH within about 5 minutes, take the
SD card to another machine (mbl-k12 is fine), mount partition 1 (FAT,
label `ROCKNIX`), and restore the `.bak-quietboot` files:

```
cp loader/entries/alarm-duolite.conf.bak-quietboot loader/entries/alarm-duolite.conf
cp extlinux/extlinux.conf.bak-quietboot extlinux/extlinux.conf
cp initrd.img.bak-quietboot initrd.img
sync
```

To roll back only the splash hold on a booted system (cmdline/initrd can
stay quiet):

```
sudo systemctl unmask plymouth-quit.service plymouth-quit-wait.service
sudo systemctl disable --now duo-plymouth-hold.service
sudo systemctl daemon-reload
```

## Visual check

SSH cannot see the panel. Please confirm by eye:

- After OpenABL, no scrolling kernel log and no systemd `[ OK ]` lines.
- The Omarchy logo stays up until the Hyprland desktop appears.
- Lowerdeck is on the bottom screen (DP-1) after login, as before.

## Verification (second reboot, 2026-12-05 23:32–23:35 JST)

SSH came back. Hyprland and lowerdeck were running; DP-1 was the bottom
screen. `plymouth --ping` was already down. `duo-plymouth-hold` logged
`exiting: hyprland`. No Plymouth error-priority journal lines.

Approximate journal times (JST):

- 23:33:11–13: `plymouth-start` (theme `omarchy`)
- 23:33:14: getty@tty1 (no deadlock)
- 23:33:27: `graphical.target` (28.040s userspace)
- 23:33:30–38: uwsm starts Hyprland
- 23:33:57: hold quits Plymouth (`SIGRTMIN+21`)

`systemd-analyze`: 2.508s kernel + 1min 632ms userspace = 1min 3.140s.

A first reboot (23:27 JST) had already confirmed the quiet cmdline and
that the machine still boots, but the splash timed out at 45s because
stock `plymouth-quit-wait` blocked getty. That ordering was then fixed
and this second reboot confirmed the hold.

The panel itself was not observed over SSH; a visual check is still
needed (see above).

## Boot fixes round 2 (.bak-boot2)

- **Penguins**: `logo.nologo` added after `quiet splash` in the BLS entry
  `alarm-duolite.conf` and `extlinux.conf` (kernel has `CONFIG_LOGO=y`, one Tux per CPU = 8).
  The verbose entry is left untouched.
- **Logo on both screens / clipped on the bottom**: the Plymouth script plugin draws one
  canvas (max width x max height) on every head, and the 800px logo overflows the
  640x480 bottom panel. New theme `omarchy-duo` (`scripts/quiet-boot/install-omarchy-duo-theme.sh`):
  images are symlinks to the stock Omarchy theme, the script is the stock one plus
  `park_small_displays()`, which moves every display except the largest one (DSI-1)
  to x/y=20000 so it only shows the plain background colour. `plymouthd.conf` -> `Theme=omarchy-duo`.
  No initrd rebuild is needed (plymouthd runs from the rootfs). DP-1 is never disabled,
  so Hyprland still gets it. If omarchy-settings updates the logo, the symlinks follow;
  if it changes omarchy.script, rerun the installer script.

### Boot fixes round 3 (.bak-boot3)

After reboot the penguins were gone, but the Omarchy logo appeared on neither
screen. The cause was not the display-picking math (the first script already
compared area, and DSI-1 at 1080x1920 is larger than DP-1 at 1280x960). The
installer rewrote `ScriptFile` by substituting the theme directory only, so it
pointed at `/usr/share/plymouth/themes/omarchy-duo/omarchy.script`, a path that
was never installed. Plymouth failed to load the theme and showed a blank
splash.

The installer now writes `ScriptFile=.../omarchy-duo.script` and also installs
`omarchy.script` as a symlink to the same file. The script itself now:

- prefers a portrait head (`height > width`, which is DSI-1) and falls back to
  the largest area
- centres the logo (and the password/progress widgets) on that head's own
  X/Y/width/height, not on the combined max canvas
- parks every other head off-canvas
- if no head can be identified, leaves the stock layout alone instead of
  showing nothing

Verified offline with `plymouthd --debug` under Xvfb, the X11 renderer, and
`PLY_CREATE_FAKE_MULTI_HEAD_SETUP=1` (800x600 + 640x480, both landscape, so
this exercises the area fallback). The script parsed and ran with no errors.
The 800x600 head showed the centred 800x188 logo; the 640x480 head was 100%
background colour. The stock Omarchy theme, by contrast, drew the logo on both
heads. Not rebooted: a live DRM test would interrupt the running Hyprland
session.

Snapshot of the broken theme: `/var/backups/omarchy-duolite/boot3-20261206-020706/`
plus `omarchy-duo.{script,plymouth}.bak-boot3` in the theme directory.

### Rollback (on the Duo, as root)

To restore the pre-boot2 cmdline and the stock Omarchy theme (penguins return,
logo on both screens):

    cp /etc/plymouth/plymouthd.conf.bak-boot2 /etc/plymouth/plymouthd.conf
    cp /boot/loader/entries/alarm-duolite.conf.bak-boot2 /boot/loader/entries/alarm-duolite.conf
    cp /boot/extlinux/extlinux.conf.bak-boot2 /boot/extlinux/extlinux.conf
    # optional: rm -rf /usr/share/plymouth/themes/omarchy-duo

To keep `logo.nologo` but go back to the stock theme only:

    sed -i 's/^Theme=.*/Theme=omarchy/' /etc/plymouth/plymouthd.conf
