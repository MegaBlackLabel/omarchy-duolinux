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

   The default entry also replaces `console=tty0` with `console=ttynull`
   (added 2026-12-11): fbcon replays the whole kernel log buffer on the
   top panel when Plymouth/Hyprland switch VTs, regardless of loglevel.
   The verbose entry keeps `console=tty0`.

   Required parameters (`rdinit=/duo-init`, `root=LABEL=STORAGE`,
   `drm.edid_firmware=DP-1:edid/bottom-screen.bin`, etc.) are unchanged.
   The verbose entry (`alarm-duolite-verbose.conf`) is left alone as a
   recovery boot (OpenABL / a temporary BLS edit can select it).

2. Custom initrd: `/duo-init` never writes to the console and never
   writes kmsg (stdout/stderr to `/dev/null` unconditionally —
   QUIET detection from the cmdline proved unreliable at boot on the
   test card, and fbcon replays the kernel buffer on VT switches
   regardless of level, 2026-12-11). Diagnostics go to
   `/boot/duo-boot.log` only. Mount and `switch_root` logic is
   unchanged. Scripts are in `scripts/quiet-boot/`.

3. `/usr/local/sbin/duo-plymouth-hold` plus
   `duo-plymouth-hold.service` (WantedBy=multi-user.target, `Type=simple`).
   It quits Plymouth when Hyprland’s instance directory appears (up to 180 s).
   Plymouth must release DRM *before* Hyprland creates its backend; waiting for
   `wayland-1` first makes Hyprland abort with `CBackend::create() failed`.
   After `plymouth quit`, the deck stays dark until `wayland-1` exists, then
   the deck stays dark until duodeck’s layer exists before the bottom backlight
   is restored — `wayland-1` alone is too early and lighting it then shows
   Plymouth’s last frame (the logo). `duo-bottom-bl-on-force.service` skips
   while the hold is active. `Type=simple` matters: as `Type=oneshot` the target waited
   for the script to finish, so multi-user/graphical stalled for the whole hold
   and uwsm’s 60 s `graphical.target` wait expired without starting Hyprland.
   The stock `plymouth-quit.service` and `plymouth-quit-wait.service` are
   **masked**. Those units are `Before=multi-user.target`, and
   `getty@tty1` has `After=plymouth-quit-wait.service`. Waiting on them
   for Hyprland deadlocks: Hyprland is started by getty autologin +
   `uwsm start hyprland.desktop`, so the splash would time out and only
   then would getty start. Omarchy's `omarchy-splash-hold.service` is not
   used; it `BindsTo=display-manager.service`, and this machine has no
   display manager.

`duo-brightness-link` also skips while `/run/plymouth/pid` exists or while
`duo-plymouth-hold.service` is active. It otherwise mirrors the top percentage
every 0.5 s and would light the deck on Plymouth's last frame (the logo).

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
`/var/backups/omarchy-duolinux/quietboot-20261205-232657/` on the rootfs.
The DTB was not modified
(`3180ef29f6ef2e66d60b77b75d774d6f91825e894484842e4d26503e1d8cb0a0`
`/boot/dtbs/qcom/sm6125-retroid-pocket-duo-lite.dtb`).

## Rollback

If the device does not come back over SSH within about 5 minutes, take the
SD card to another machine (k12 is fine), mount partition 1 (FAT,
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
- Duodeck is on the bottom screen (DP-1) after login, as before.

## Verification (second reboot, 2026-12-05 23:32–23:35 JST)

SSH came back. Hyprland and duodeck were running; DP-1 was the bottom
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

Snapshot of the broken theme: `/var/backups/omarchy-duolinux/boot3-20261206-020706/`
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


## Boot fixes round 4 (.bak-boot4)

The top-screen logo was centred correctly, but the bottom screen (DP-1) still
showed the large clipped Omarchy logo. Parking the second Plymouth head with
`Window.SetX/SetY` works under the X11 fake-multi-head renderer (distinct
offsets) but not on this device's DRM heads, which appear to share one sprite
origin (each framebuffer starts at 0,0), so the same logo is drawn on both
panels.

Fix: keep the *bottom* panel backlight at 0 from the moment it appears until
Hyprland has the display, then restore it.

- Backlight: `/sys/class/backlight/serial0-0` (driver `wl818s-backlight`,
  consumer `platform:panel-bottom`). The top screen is
  `/sys/class/backlight/backlight` (pwm-backlight, consumer `mipi-dsi:...`)
  and is never written.
- `scripts/quiet-boot/duo-bottom-bl` (`off`/`on`/`status`): saves the current
  value to `/run/duo-bottom-bl.saved` (default 200) before zeroing; `on` is
  idempotent.
- Udev `61-duo-bottom-bl.rules` (`ACTION=="add"` only) and
  `duo-bottom-bl-off.service` (`Before=plymouth-start.service`) both call `off`.
- Restore paths: `duo-plymouth-hold` (after `plymouth quit`, and on EXIT/TERM),
  `duo-bottom-bl-on.service` (`After=duo-plymouth-hold.service`; it will not
  un-blank while `/run/plymouth/pid` still exists), and a last-resort
  `duo-bottom-bl-on.timer` at 75s that starts `duo-bottom-bl-on-force.service`
  (`duo-bottom-bl on force`).

The omarchy-duo theme (top-screen placement) is unchanged.

Verified on the Duo (reboot 2026-12-06 02:34 JST Asia/Tokyo; no further
reboot). Journal:

- 02:34:00 udev: `duo-bottom-bl off` on `serial0-0`, `actual=0` (top PWM
  backlight left at 200).
- 02:34:04 `duo-bottom-bl-off.service` then `plymouth-start`.
- 02:34:53 hold exited (`timeout` at 45s; Hyprland came up shortly after)
  with `on ... was=0 target=200 actual=200`. So the bottom backlight stayed
  0 for the whole splash, then was restored.
- After login: DSI-1 and DP-1 present, `duodeck` active, no plymouthd,
  both backlights 200.

開発者 confirmed visually (t253u) that the bottom screen no longer
shows the logo. A first verification boot had a typo in the hold script
(`if plymouth_gone();`) and a plymouth `--debug` drop-in that logged to
tty1; both were removed before this boot.

### Rollback (boot4 only, on the Duo, as root)

    systemctl disable --now duo-bottom-bl-off.service duo-bottom-bl-on.service duo-bottom-bl-on.timer duo-bottom-bl-on-force.service
    cp /usr/local/sbin/duo-plymouth-hold.bak-boot4 /usr/local/sbin/duo-plymouth-hold
    rm -f /etc/udev/rules.d/61-duo-bottom-bl.rules
    rm -f /usr/local/sbin/duo-bottom-bl
    rm -f /etc/systemd/system/duo-bottom-bl-off.service \
          /etc/systemd/system/duo-bottom-bl-on.service \
          /etc/systemd/system/duo-bottom-bl-on-force.service \
          /etc/systemd/system/duo-bottom-bl-on.timer
    systemctl daemon-reload
    udevadm control --reload
    /usr/local/sbin/duo-bottom-bl on 2>/dev/null || echo 200 > /sys/class/backlight/serial0-0/brightness
    # Snapshots also at /var/backups/omarchy-duolinux/boot4-*/


## Boot fixes round 5 (initramfs runner, backlight re-assert, unlock-gated restore)

2026-12-11 test-card boots (photos 18:49-18:51 JST) showed three regressions
against round 4: (1) `duo-init:` log lines on the top screen before the
splash, (2) the bottom screen lit again mid-splash (large clipped logo),
(3) a login-like console flash near Plymouth exit, and (4) the bottom
panel lit for the whole startup-lock period.

Root causes found:

- The running `/duo-init` is the copy inside `/boot/initrd.img`, not the
  rootfs `/duo-init`. `rdinit=/duo-init` resolves in the initramfs first,
  so installing the silent v4 script to the rootfs never took effect; the
  initramfs copy still prints its `L()` lines to console/kmsg. Fix is to
  rebuild `initrd.img` with the v4 script (backup kept on FAT).
- The udev `off` did fire (18:49:29, `actual=0`), but
  `systemd-backlight@serial0-0` restored saved brightness at 18:49:33 and
  driver modesets can rewrite it too (a later restore logged `was=199`).
  Fix: mask `systemd-backlight@serial0-0.service`, and have
  `duo-plymouth-hold` re-assert `off` on every poll until unlock.
- The hold restored the backlight as soon as duodeck's layer appeared
  (or its wait timed out), i.e. while the startup lock was engaged.
  The hold now waits for `omarchy-shell lock status` to report unlocked
  (bounded by failure count and a 3600s cap) before restoring.
- Plymouth quit timing must stay at Hyprland instance-socket existence.
  Waiting for `hyprctl` IPC deadlocked on 2026-12-11: Plymouth still
  held card0, aquamarine got "Could not take device: Device or resource
  busy" and Hyprland aborted in initServer. Plain `plymouth quit`
  (not `--retain-splash`) plus clearing tty1 before quit is the
  proven handover; do not "improve" the trigger again.

Rollback additions (on top of round 4):

    systemctl unmask systemd-backlight@serial0-0.service
    cp /usr/local/sbin/duo-plymouth-hold.bak-preunlock /usr/local/sbin/duo-plymouth-hold
    cp /boot/initrd.img.bak-preunlock /boot/initrd.img   # if rebuilt

## Boot fixes round 6 (cover holds until lock, /boot device timeout 30s)

2026-12-11 20:04 test-card boot, owner-confirmed improvements and leftovers:
logo shows, all log text gone (initrd v4 verified). Remaining: long dark
stretch before the logo, a desktop flash before the lock screen, and the
pattern lock feeling unusable for ~1 minute. Instrumented PatternView
timestamps showed verify itself takes 80 ms — the wait was almost entirely
"lock not engaged yet": duo-lock-at-start polls shell IPC, which becomes
ready only after the main shell's plugins load (25-100 s after Hyprland
start), while the stock startup cover reveals at shell-ready or 10 s.

Fixes:

- `scripts/omarchy/startup-cover-hold-lock.sh`: defer the cover reveal
  until `omarchy-shell lock status` reports the session locked (180 s
  fallback for duo.nolock recovery boots). Locked-only, not merely
  requested: revealing on request exposed the notifications sitting
  under the cover during the ~0.7 s screen-stabilizing window. Also
  slows the fake progress curve (stock saturates at 95% in ~2 s).
  Backup: `startup-cover.qml.bak-duo-lockhold`.
- `/boot` fstab `x-systemd.device-timeout=10s` → `30s` (build script and
  specs updated): coldplug needs ~8 s to create the by-label symlink, so
  10 s timed out, failed the mount, and the retry + fsck delayed the
  Plymouth paint by ~3.5 s.
- `duo-plymouth-hold` v5: lock polling needs WAYLAND_DISPLAY +
  HYPRLAND_INSTANCE_SIGNATURE in its env to reach the shell IPC from the
  root-started unit, and `requested:false` only counts as unlocked after
  a lock request was actually seen (or a 240 s grace) — otherwise the
  hold restored the backlight one poll before the startup lock engaged.
  Restore trigger is lock-engage, not unlock: duodeck maps under the
  lock by design (keyboard on the bottom panel during lock), so the
  panel lights when the lock engages and stays lit after unlock.

## Boot fixes round 7 (lock-at-start retry, pattern visibility, boot speed)

Findings from the 21:08 and 22:15/22:40 test-card boots:

- `duo-lock-at-start`'s 60 s IPC poll budget could expire before the
  shell finished loading plugins (25-100 s+), leaving the session
  unlocked. It now polls up to ~150 s and re-sends the lock request
  until `requested/locked` confirms. (A pattern-client warm-up was
  tried and reverted: it delayed the lock request by ~24 s.)
- The pattern pad lives on the BOTTOM screen (`lockSurface.bottomScreen`).
  Keeping the bottom backlight off until unlock made pattern entry
  blind; the hold now restores at lock-engage. Hyprland 0.57 socket2
  has no session-lock event (verified live), and `omarchy-shell lock
  status` replies lagged 10-40 s during lock setup, so the hold also
  watches the shell log for `session-locked=true` (fast path,
  ~1-4 s). Pattern verify itself is fast (80-100 ms warm).
- Lock wallpaper is WebP; without qt6-imageformats the lock surface
  painted ~12 s late and notifications showed through. Installed
  qt6-imageformats (pacman needs `--disable-sandbox` on this kernel).
- Notifications hid cards while the startup-cover socket exists
  (`scripts/omarchy/notifications-hold-cover.sh`): bootIntro's
  startupPending clears at shell-ready, promoting the window above
  the held cover.
- Boot speed: critical chain to graphical.target was
  sysinit→...→duo-modem (15.6 s serial remoteproc+wlan waits,
  `Before=NetworkManager`)→NetworkManager (21 s)→tailscaled.
  duo-modem now loads ath10k in parallel with the remoteproc wait
  (0.2 s polls), and a drop-in clears the `Before=` ordering so NM
  starts in parallel. Also: mask covers the serial 30 s /boot
  device-timeout retry (see round 6), and the startup cover itself
  launches ~19 s after Hyprland starts (autostart.lua load latency
  on SD); Plymouth's held frame covers that gap visually.

## Boot fixes round 8 (Wi-Fi pd-mapper path, early cover)

Wi-Fi had been silently dead on the test card: pd-mapper read the
kernel `firmware_class.path` sysfs parameter (empty), failed with
"Cannot open firmware path: : No such file or directory", and died
on start-limit; without PD maps ath10k_snoc's QMI handshake never
completed and wlan0 never appeared (driver bound, zero ath10k
kernel logs). Firmware actually lives under
`/usr/lib/firmware/updates/`. Fix: top-level symlinks
`qcom -> updates/qcom`, `ath10k -> updates/ath10k` (live + image
overlay) and `duo-fw-path.service` writing
`/usr/lib/firmware` to the sysfs parameter Before=pd-mapper.
Verified live 2026-12-12: pd-mapper active, ath10k probes
(chip_id/firmware lines), wlan0 registers. Note: parallel
`modprobe ath10k_snoc` before remoteproc-up also breaks the probe
(wlan0 absent) — the serial order in duo-modem is required; the
`Before=NetworkManager` ordering was removed from the unit itself
(an empty drop-in `Before=` does not clear it).

Boot handover black gap: Plymouth quits at Hyprland socket
existence (~66 s mono) but the startup cover launched at ~98 s
(autostart.lua load latency) and took ~19 s to load, leaving
~50 s of black root window. `duo-startup-cover.service` (user
unit) now launches the cover at graphical-session via a wrapper
that waits for the Hyprland instance; `launch-shell-cover-guard`
stops omarchy-launch-shell from starting a second instance while
the cover socket exists. Graphical target also dropped to ~40 s
with the modem/NM ordering fix (was 56-61 s).

Cover reveal is now on locked polls alone (the shell's socket
reveal may never arrive; observed cover held to its 180 s fallback
and showing over the desktop after unlock), and the fake progress
bar is Timer-driven at a 10 s curve (the stock Stopwatch freezes
under reduceMotion; Plymouth usually quits near 95%, pinning the
bar). Pattern entry works on first tap after the pattern screen
appears (bottom panel lights ~1-4 s after lock-engage via the
shell-log fast path; verify ~0.1-4 s cold).

## Boot fixes round 9 (waitenv budget, ALSA deferral, early-cover revert)

Two consecutive test-card boots (01:20, 01:31, 01:42) lost the session
entirely (black screen, Hyprland killed). Two distinct causes:

1. Early-cover crash loop (01:20): duo-startup-cover's env lacked
   WAYLAND_DISPLAY, quickshell aborted on wl_display, and
   Restart=on-failure against graphical-session-pre.target produced
   a destructive transaction that tore down the  uwsm session.
2. waitenv budget (01:31, 01:42): Hyprland's env export took
   24-43 s on slow boots (SD contention), exceeding uwsm's internal
   30 s `UWSM_WAIT_VARNAMES_TIMEOUT` budget; session teardown then
   SIGKILLed Hyprland. (A broken unit edit — ExecStart deleted by a
   line-range mistake — added noise on the 01:31 boot but was not
   the killer.)

Fixes:

- `UWSM_WAIT_VARNAMES_TIMEOUT=120` via environment.d (uwsm writes
  matching TimeoutStartSec drop-ins itself), plus a manual
  wayland-session-waitenv override drop-in as belt and suspenders.
- duo-alsa-route waits for `omarchy-shell shell ping` before the
  PipeWire profile flips, out of Hyprland's backend-init window.
- Early cover service REMOVED from the device (unit deleted,
  wrapper/unit fixed in repo but disabled): the ~50 s Plymouth→cover
  black gap remains acceptable cost vs session-death risk. Revisit
  only with the fixed wrapper proven on a sacrificial boot.
- Hold quits Plymouth immediately on instance detection (no settle
  sleep); journal-verified lag lock-engage→bottom-light ~2-5 s.
- Wi-Fi: wlan0 registers every boot now (pd-mapper + fw_path
  service + symlinks); MBL-WIFI profile autoconnect enabled.
  Note the test card's LAN lease is 192.168.1.231 (same address
  previously recorded for the live device — DHCP, verify identity
  by machine-id before any cross-device work over USB gadget,

## Known-good state (2026-12-12 02:36 boot, owner-confirmed)

Best state so far on the test card — do not churn without new evidence:

- Session survives slow Hyprland starts (waitenv budget 120 s);
  graphical target ~32 s, welcome ~60 s, env vars by ~90 s.
- Duo cover (minimal QML) launches at graphical-session, maps
  ~15-30 s later; Plymouth quit retains the splash frame, so the
  logo→cover transition no longer goes fully black for long stretches
  (residual gap ~28-36 s while Hyprland's backend initializes).
  Progress bar Timer-driven, ~95% by reveal. Notifications hidden
  while the cover socket exists (fail-closed gate).
- Lock engage detected ~1-4 s (shell-log marker); bottom panel lights
  at engage. Deck starts at autostart (no lock gate; invisible under
  the backlight-off hold, layer ready before engage, so it is simply
  there at unlock). Pattern pad on DP-1: bottomScreen is imperative
  with engage-time + retry-until-screen-assigned refresh (a reactive
  binding stuck false — WlSessionLockSurface screen/size are
  non-bindable — and the plain imperative version raced screen
  assignment; both left the pad invisible on some boots, forcing
  password entry while deck raw-touch keys strayed into the
  password field). Pattern client pre-spawns at shell load.
  Login completes a few seconds after pattern verify (secure/PAM
  latency varies 0.2-36 s by boot load; input itself is not gated
  on secure). Stale "Wrong attempts" subtext comes from the pattern
  daemon's persisted prev_fails counter and clears on the next
  successful pattern unlock.
- Wi-Fi registers every boot (pd-mapper + fw_path service +
  firmware symlinks); MBL-WIFI autoconnect on.

Deployed hashes (test card, 2026-12-12 02:36 boot):

    duo-plymouth-hold          384f253c
    duo-modem                  a978c575 (serial order, 0.2 s polls)
    duo-lock-at-start          00373352 (retry-until-confirmed)
    duo-duodeck.sh             a3dc0e68 (qslog-marker lock wait)
    duo-cover.qml              b895c5db (socket contract, stock-size logo)
    duo.lock/Service.qml       502e8f95 (engage-time refreshBottomScreen)
    duo.lock/PatternView.qml   8f5e2c15 (instrumented, client pre-spawn)

Machine-id (test card): 20c6350160fe4c68af8a2ec846f0e4df.
Live device likely has the same pd-mapper/Wi-Fi death (Tailscale
offline); fix via USB with machine-id identity check before any
sudo work (both devices share gadget IP 10.55.0.1 depending on
which is plugged into zx01).

## Boot speedup round (2026-12-12, bootspeed)

Measured on the test card (machine-id `20c6350160fe4c68af8a2ec846f0e4df`),
one boot before vs one boot after; SD cold-cache variance is large
(kernel phase alone swung 7.192s → 5.390s), so treat single-boot mono
deltas as indicative, not exact.

| Metric | Before | After |
|---|---|---|
| `systemd-analyze time` total | 1min 40.110s | 30.194s |
| `wayland-wm-env` (uwsm preloader) blame | 11.139s | 1.924s |
| Preloader silence (start → first output) | 40.57→50.91 (10.3s) | 54.87→56.01 (1.1s) |
| Hyprland welcome (mono) | 56.25s | 60.00s |
| Plymouth quit / logo-off (mono) | 56.73s | 60.46s |
| Login session opened (mono) | 30.57s | 30.98s |

The preloader's own work was always ~1s (warm run 1.65s); the 10s was
cold-start contention at mono 40–51 (fcitx5/wireplumber/pipewire/uwsm
all cold-loading from SD in parallel). Login shell profile is innocent
(`bash -lc` ≈100ms warm; `~/.bashrc` is 10 lines). The logo-off mono
regressed on this single after-boot because the user-manager ramp
took 21s instead of 7s (boot-to-boot variance); perceived boot also
gains the loader change below, which is pre-kernel and invisible to
mono timestamps.

Changes (apply/rollback scripts in `scripts/bootspeed/`):

- `duo-warm-cache.service`: read session-critical binaries
  (`uwsm`, `login`, `dbus-broker`, `systemd`, `fcitx5`, `wireplumber`,
  `pipewire`, plus `pam_unix.so`/`pam_systemd.so`) in the existing
  `ldd` loop before the QML bulk read. Repo copies:
  `scripts/quiet-boot/duo-warm-cache.service` and
  `image-build/overlay/etc/systemd/system/duo-warm-cache.service`.
- `duo-diag.service`: dropped `ExecStartPre=sleep 30` and `[Install]`;
  new `duo-diag.timer` (`OnBootSec=90s`) triggers it. This removes
  diag from the measured boot path (userspace total above) and its
  SD/FAT activity from the session-start window.
- `/boot/loader/loader.conf`: `timeout 5` → `timeout 1` (~4s perceived).

Not changed: `duo-modem.service` still gates `graphical.target`
(8.19s on the chain, graphical at 24.796s userspace) — the
getty/user-session path already bypasses it, so deferring it would
not move the desktop. `duo-alsa-route` (44s blame after) polls
`omarchy-shell shell ping` by design; left alone.

Backups: device `/var/backups/omarchy-duolinux/bootspeed-20261212-174126/`
plus pre-change snapshot `~/bootspeed-snap-20261212-165343/` in the
alarm home. Rollback: `bash ~/rollback-bootspeed.sh [backup-dir]`
(device) or `scripts/bootspeed/rollback-bootspeed.sh` (repo).

Deployed hashes (test card, 2026-12-12 bootspeed boot):

    duo-warm-cache.service     32a9ac17 (scripts/quiet-boot + image overlay)
    duo-diag.service           1b77949f (sleep30/Install removed)
    duo-diag.timer             3aca7def (OnBootSec=90s)
    loader.conf                timeout 1 (was 5)

Post-boot checks: 0 failed units (system + user), duodeck layer
mapped on DP-1, wlan0 UP with MBL-WIFI connected, duo-diag.timer
fired at boot+90s.
