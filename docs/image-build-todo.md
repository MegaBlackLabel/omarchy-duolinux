# Image-build TODO

Items already applied on the live Duo Lite SD install that should be folded
into `build-alarm-duolite.sh` / the image overlay the next time the card
image is rebuilt. Do not flash or rewrite a card until that rebuild is
reviewed.

- [x] Quiet fan DTB (already documented in the README). Keep the stock DTB
  as `.dtb.stock`. (Folded in 2026-12-10; hashes verified on the built image.)
- [x] omarchy-duodeck on the bottom screen, fcitx5 + Mozc, and the
  autostart switch away from wvkbd. (Live duodeck binary folded in.)
- [x] Cursor flicker workaround (`cursor:hide_on_touch` vs Omarchy bar
  glassy toggle reload). (`input.lua` in the user overlay.)
- [x] Pad: two-finger tap = right click; two ways to drag; three-finger
  swipe = scroll. Real drag-and-drop hand-verified 2026-12-11 (Thunar
  file->folder from pad view and keys-view pad, real fingers; browser
  D&D still untested). Two-finger hold opens the context menu (see
  omarchy-duodeck STATUS 2026-12-11).
- [x] Packages already needed on the live system: `socat`,
  `xdg-terminal-exec`, `upower`. Dictation (voxtype) is optional / AUR.
- [x] sshd: listen on Wi-Fi, key-only auth; Tailscale.
- [x] **Quiet boot (see `docs/quiet-boot.md`):** (cmdline/`duo-init`/hold units
  folded into the Stage B build 2026-12-10; the `omarchy-duo` theme itself is
  created by stage2 step 9b after Omarchy is installed.)
  - Default BLS + extlinux cmdline: add
    `quiet splash loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0`.
    Keep a verbose entry without those flags.
  - Keep the custom `rdinit=/duo-init` initrd; do **not** replace it with a
    generic mkinitcpio Plymouth image.
  - Ship the patched `/duo-init` (silent when `quiet` is set) from
    `scripts/quiet-boot/duo-init`.
  - Install Plymouth from the official repos, set the Omarchy theme
    (already the Omarchy default).
  - Install `scripts/quiet-boot/duo-plymouth-hold` and
    `duo-plymouth-hold.service`. Mask stock `plymouth-quit.service` and
    `plymouth-quit-wait.service` so getty autologin is not ordered after
    Plymouth quit (otherwise the splash hold deadlocks Hyprland).
- [ ] Do not touch ABL or the eMMC in the image build.

- [x] **Quiet boot, rounds 2–4 (see `docs/quiet-boot.md`):**
  - Add `logo.nologo` after `quiet splash` in the default BLS and extlinux
    entries (leave the verbose entry alone).
  - Install the `omarchy-duo` Plymouth theme from
    `scripts/quiet-boot/install-omarchy-duo-theme.sh` and set
    `Theme=omarchy-duo` in `plymouthd.conf`. This centres the logo on the
    top screen (DSI-1).
  - Blank the bottom panel backlight (`serial0-0` / `panel-bottom` only)
    during the splash: install `duo-bottom-bl`, the udev rule, and the
    `duo-bottom-bl-off`, `duo-bottom-bl-on`, and `duo-bottom-bl-on-force`
    units plus the 75s timer. Patch `duo-plymouth-hold` so it restores the
    backlight after `plymouth quit` and on EXIT/TERM. Never write the top
    screen's PWM backlight.
- [x] **User-side overlay (see `docs/live-user-config.md` and `overlay/alarm/`):**
  (Copied into the image with duodeck/duopad binaries 2026-12-10, except the
  two post-Omarchy steps noted below.)
  - omarchy-duodeck autostart (`duo-duodeck.sh`), `duodeck.service`,
    `duodeck-watchdog` timer/service, `duo-pin-dsi1` service/script.
    Enable `duo-pin-dsi1.service` only. Do not enable `duodeck.service` or
    `duodeck-watchdog.timer`; `duo-duodeck.sh` (from Hyprland autostart)
    starts both when the session begins.
  - `duo-dsi1-menus.lua` plus `require("hypr.duo-dsi1-menus")` in
    `hyprland.lua`.
  - `input.lua`: map `himax-touchscreen` to DSI-1 and `generic-ft5x06-(a0)`
    to DP-1; cursor `hide_on_touch = false` and `hide_on_key_press = false`.
  - Pro-audio persistence: `50-duo-lite-audio.conf`, `duo-alsa-route.sh`,
    `duo-alsa-route.service` (enable for `default.target`), and the user
    `~/.config/alsa/asound.state`. Do not overwrite `/var/lib/alsa/asound.state`.
  - After installing voxtype (optional): `voxtype config set osd.enabled false`, `voxtype config set audio.device pipewire`, `voxtype config set whisper.language ja` (see `live-user-config.md`).
  - Ship `duopad.service` + `~/.local/bin/duopad` (gamepad -> Omarchy Pocket chords; HOME = SUPER).
  - Ship `duo-brightness-link.service` + `/usr/local/bin/duo-brightness-link` (top/bottom backlight percentages linked; the bottom is `serial0-0`).
  - Run `scripts/omarchy/bar-touch-drag-threshold.sh` (omarchy bar drag threshold 4px -> Qt startDragDistance) and `omarchy-restart-shell`; re-run after omarchy upgrades (issue #20310, fix PR #20316).
- [x] Packages: `python-gobject` (idle plugin screensaver helper) and `bluez-tools` (`bt-agent`) are in the build package list.
- [x] 16px text: `overlay/alarm/.config/omarchy/shell.toml` ships
  `[font] base-size = 16` (verified identical to live 2026-12-11); run
  `omarchy-display-text-size 16` once post-stage2 on a new image.
- [x] Keyboard-panel dismiss twin kept off DP-1 (applied on live;
  `scripts/omarchy/keyboard-panel-no-deck-dismiss.sh` + shell restart
  remains a post-stage2 step on new images).
- Lock screen: `overlay/alarm/.local/share/duo-lock` ships `Service.qml`/`PatternView.qml` + `install-duo-lock.sh`; `duo-lock-install` (autostart) sets up the clone. `overlay/alarm/.config/omarchy/shell.json` carries `plugins: [duo.lock]`, `disabledPlugins: [omarchy.lock]`, `idle: {lock:0, screensaver:0}`. (The `duo.settings` QML plugin was retired 2026-12-13; settings now live in duodeck's internal GPUI screen.)
- Lock screen: pattern pad on DP-1 (`duo.lock` clone + `tools/pattern-view`), password on DSI-1. `"idle": {"lock": 0, "screensaver": 0}`; startup lock via `duo-lock-at-start`; `omarchy-sleep-lock.service` enabled for resume-from-suspend. Power button `duo-power-button`: first press blanks and arms a 5-minute suspend (`duo-blank-suspend.timer`), second press wakes; suspend resume shows the lock. The suspend delay is a setting: `suspend_after` in `~/.config/duo/lock.conf` (default 300 s, 0 disables; read by `duo-power-button`, see `docs/pattern-lock.md` §11).

- [x] First boot without a keyboard (2026-12-10 boot test): no `chage -d 0`
  forced password change (it dead-ends the Duo at a tty prompt; the password
  is set by provisioning/OSK later), the bundled background-only
  `omarchy-duo` Plymouth theme ships so the stock Arch logo never shows
  (stage2 replaces it with the real theme), and `$WORK/authorized_keys`
  (owner public key, not committed) is installed for SSH-only access.

Post-stage2 steps (run on the booted new image, not part of the Stage B build):
- `scripts/omarchy/bar-touch-drag-threshold.sh`, then `omarchy-restart-shell`. (done 2026-12-16)
- `scripts/omarchy/keyboard-panel-no-deck-dismiss.sh`, then `omarchy-restart-shell`. (done 2026-12-16)
- Merge `overlay/alarm/.config/hypr/bindings.lua.snippet` into
  `~/.config/hypr/bindings.lua` (stage2 copies the stock template only;
  the duo overrides — power-button rebind, SUPER+CTRL+L unbind,
  `window_direction_monitor_fallback = false` — are not in it). (done 2026-12-16)
- `scripts/omarchy/patch-external-monitors.sh` (lid-clamshell DP-1
  exclusion; needs sudo on the booted image). (done 2026-12-16)
- Refresh the staged duodeck binary before flashing: the 2026-12-10 image
  carries `c08ee2ae...` (2026-12-07); current live is `4daf511d...`
  (omarchy-duodeck `e5da2f1`). Copy a fresh cross-build to
  `~/duolite-sd/work/duodeck` and rebuild, or scp it after first boot.
  (done 2026-12-16 on the test install: zx01 cross-build `620b1dda...`
  from omarchy-duodeck `a6c74fe` + working tree, scp'd after first boot;
  restart duodeck.service after any DP-1 scale change so its layer is
  recreated at the new logical size. The v021 image now carries `620b1dda`
  natively; on its first boot the uwsm autostart scope for duo-duodeck.sh
  did not execute the script once (manual run recovered it) — watch for
  this on fresh boots)
- `omarchy-display-text-size 16` once (the `shell.toml` already ships in the overlay). (done 2026-12-16)
- `scripts/omarchy/disable-agents-panel.sh`, then `omarchy-restart-shell`
  (agents panel: 900 s collector sweeps plus a 30 s limits-retry treadmill
  for unreachable providers; pointless on the Duo with no agent accounts).
  (done 2026-12-17)
- Real-app drag-and-drop visual check from the pad (duodeck gestures are folded in).
  (done 2026-12-16 on the test install: file-manager drag-and-drop from the
  pad worked. Note: after changing DP-1 scale, duodeck kept its pre-change
  1280x960 layer geometry until `systemctl --user restart duodeck.service`.)
- `scripts/omarchy/install-duosteam.sh` (Steam runtime: DepotDownloader
  linux-arm64 + Wine/Box64 + DXVK 2.7.1 + gbe_fork shims; post-stage2).
  Installed on the test device 2026-12-16 (DepotDownloader native arm64
  binary runs; DXVK/gbe staged). ALARM aarch64 has no wine package, so
  Hangover Wine 11.16 + FEX arm64ecfex.dll were cross-built (ALARM chroot
  on the build host, i386 archs dropped) and deployed to /usr/local on
  2026-12-17; an x86_64 smoke PE (PuTTY) ran under it via duosteam-run.
  Real game test still pending. Game execution deferred (2026-12-18):
  on the VA48 kernel (7.2.11-nf-va48-a73-p3) x86_64 PE under FEX hangs
  in wineboot (setupapi INF step; the same binaries worked on the
  non-VA48 7.2.11-nf kernel), and this build dropped i386 (the downloaded
  title is 32-bit). Revisit path: rebuild with i386 + wowbox64 on a
  non-VA48 kernel image. Retested 2026-12-21 on the 7.3.8-nf-va48-a73 test
  install (v023): PuTTY (x86_64 PE) launched under Hangover+FEX, rendered
  its window and responded to clicks, so the VA48 wineboot hang does not
  reproduce as a launch blocker on 7.3.8 (`wineboot --init` itself still
  exceeds 300s with winedevice/rpcss guest errors, and a degraded SD
  write path confounded the SD-prefix run; a tmpfs prefix gave the
  verdict). The Steam client SIGILL (caspal LSE) remains on any kernel.
  Later the same day, on a fully initialized prefix (Wine Mono prompt
  cancelled), PuTTY crashed immediately with c000001d (illegal
  instruction, LSE class) under both duosteam-run and direct wine; the
  earlier launch success used a partially initialized prefix. Suspected
  FEX build host-feature mismatch for Kryo 260 (ARMv8.0), not a kernel
  7.3.8 regression. Same day: rebuilt FEX with
  `-DTUNE_ARCH=armv8-a -DTUNE_CPU=none -DENABLE_LTO=OFF` (bylaws
  llvm-mingw 20250920); the old dll carried 216 LSE instructions
  (caspal/ldaddal/…), the rebuilt one has zero. PuTTY then launched
  and rendered its window on a fully initialized prefix. Build tree:
  `~/hangover-src/fex/build_ec_v8a`; updated install tarball:
  `~/hangover-build/hangover-install-v8a.tar.gz` (libarm64ecfex.dll
  sha256 `c504ebe1...`). DF v53.18 (x86_64) then launched via
  duosteam-run on 2026-12-22 and reached its title screen (window-frame
  flicker from wined3d backbuffer resize errors; the game itself runs).
- Session autostart gap (found 2026-12-16): a fresh image boots to an
  autologin tty1 shell without Hyprland. The wayland-wm user service fails
  in uwsm env-preloader (ENOTTY determining the VT session) when started
  by the user manager, and the ALARM-default `~/.bash_profile` has no uwsm
  autostart (Omarchy's profile normally arrives via omarchy-apply-system,
  which cannot run on ext4 — snapper/btrfs). Fixed 2026-12-17: the overlay
  `~/.bash_profile` waits for Plymouth to exit (duo-plymouth-hold times out
  at 180s) and then execs `uwsm start hyprland.desktop` (guarded by
  `command -v uwsm` + a once-per-boot flag so pre-stage2 boots stay a plain
  shell); verified by reboot
  — the desktop autostarts with no manual steps. Root cause: Plymouth
  still owns tty1 when the preloader runs at boot, so its VT-session
  lookup fails with ENOTTY.

Upstream duolinux (fetched 2026-12-15, `refs/remotes/upstream/main` =
`fa6a331`): 90 commits past v0.1.0, a published v0.2.0 SD image (2026-12-13),
and Waves 1-4 on main (kernel 7.3.8 patch set `kernel/patches/7.3.8`, Mesa
26.3.2-w4 `patches/mesa`, FEX-2612 `patches/fex`, DXVK ARM64EC
`patches/dxvk`, Qt duosteam launcher `duostack/apps/duosteam`). The DTB did
not change upstream (the quiet-fan DTB stays valid).
Folded in now: kernel version detection (`image-build/scripts/detect-kver.sh`,
used by `build-alarm-duolite.sh`) so a v0.2.0-or-newer ref image dropped into
`$WORK` rebuilds without script edits; and the post-stage2 Steam runtime
installer above (upstream duosteam-run env defaults, Arch-adapted).
Not folded in: the custom Mesa/FEX/DXVK-ARM64EC/Wine-Hangover cross-build
stack and the Qt duosteam app (Debian/KDE-specific; needs a stage2 device
verification pass first). Device verification of both remains pending with
the stage2 boot test.

2026-12-10 rebuild: `alarm-duolite-sd.img` (sha256
`f6632ccb20de2634fa16b864e2e90397187e17eb42beac33bdc890e7cf96152d`,
disk-verified against `SHA256SUMS` 2026-12-11; an earlier note citing
`f8f52bd0...` matched no file in `work/`) built on zx01
under `~/duolite-sd/work/`, flashed to the test SD card only and verified
offline. Booting it and running stage2 are still pending.

Post-stage2 hardware note (2026-12-11): ALARM extra hyprland 0.57.2-4 kills
duodeck on layer-shell restack (protocol error on recreated surface); the
omarchy repo hyprland 0.57.2-12.1 does not. The omarchy build needs
libhyprgraphics.so=6-64, but ALARM extra ships 0.8.0 (so=7). Workaround
used on the test card: build hyprgraphics v0.7.0 from source (CMake),
package it as `libhyprgraphics-so6` providing `hyprgraphics` and
`libhyprgraphics.so=6-64`, remove hyprland from IgnorePkg, then install
omarchy hyprland. Folded into stage2 on 2026-12-10 (its section 6 builds the so6
package from source before installing omarchy).

2026-12-11 audit (live vs `overlay/alarm/`): 27/28 compared files are
identical; `shell.json` drifted (bar layout: menu/workspaces moved
left -> centerBegin) and was synced live->repo. Two live regressions
found: `~/.config/hypr/bindings.lua` was reset to the stock template
(duo overrides survive only in `bindings.lua.snippet` on the device;
XF86PowerOff opened the system menu again) — re-merged on live
2026-12-11 (backup `bindings.lua.bak-pre-restore`, verified via
`hyprctl binds`), the lid clamshell patch was absent from
`omarchy-hw-external-monitors` (no `.bak-duo`) — applied on live
2026-12-11 via `scripts/omarchy/patch-external-monitors.sh`.
`duo-brightness-link.service` was likewise disabled/inactive on live
despite the enabled note in `docs/live-user-config.md`; re-enabled
2026-12-11 (verified enabled+active, top/bottom percentages match).
Boot test on the 2026-12-10 test card (2026-12-11): quiet boot works
(bottom backlight blanked before Plymouth starts, verified in journal),
but the first boot shows duo-init text on the top screen (the QUIET
cmdline read raced at boot — hardened in `scripts/quiet-boot/duo-init`:
retry the read, default quiet, stdout to /dev/null when quiet), a dark
gap, then Omarchy's own startup-cover splash on BOTH screens while the
shell loads (~30 s first boot; Plymouth phase itself is top-only).
Pattern lock ignores input for ~60 s after failed attempts: the server
lockout (5 fails → 30 s, doubling) was only surfaced after a submit;
`PatternView.qml` now shows the countdown from the status reply.
Fixes in repo; the test-card `sudo cp` update is superseded by the next
rebuild, which ships them. Hold poll re-checked 2026-12-16: the
duodeck_ready `hyprctl` loop that burned ~10 s CPU per boot was removed
in the hold rewrite (`hypr_ready` is a socket-existence check only, and
the lock IPC is throttled to ~5 s behind the qslog fast path), so the
remaining 0.2 s polls are file checks and `POLL_INTERVAL` stays 0.2 —
a 0.5 s bump only delays ready detection and therefore Plymouth's quit.
Follow-up on the same boots (2026-12-11): the both-screens logo after
Plymouth is Omarchy's `omarchy-startup-cover` (one splash window per
output while the shell loads; Plymouth's own phase stays top-only with
the bottom backlight blanked, verified in journal). Post-stage2 script
`scripts/omarchy/startup-cover-primary-only.sh` restricts the cover to
DSI-1 (backup `.bak-duo`). The deck also appears briefly before the
startup lock engages (duodeck autostart maps before duo.lock finishes
loading on slow boots) — accepted for now, seconds on a warm boot.
duo-init went structurally silent (stdout to /dev/null always, kmsg at
priority 3 + boot log file) after two QUIET-detection attempts still
leaked lines to tty0 on the test card.
Follow-up (same day): with the structural duo-init silence installed,
the top screen STILL showed text at boot on the test card. Cause: not
duo-init output but fbcon replaying the kernel log buffer on VT switch
(level-blind), so the default boot entry now uses `console=ttynull`
instead of `console=tty0` (build script + live test-card entries via
sed; verbose entry keeps tty0). duo-init journal lines remain (kmsg
priority 3) for post-boot debugging.
Follow-up 2 (same day): ttynull REGRESSED the test-card boot —
plymouthd segfaulted in strcmp from main at daemonize (3/3 tty0 boots
fine, 1/1 ttynull boot crashed; console text then fills the screen
for the whole boot because Plymouth never takes the display).
Reverted to `console=tty0` on the test card; default entry stays tty0
until a replay-safe alternative is proven. duo-init now writes no
kmsg at all (boot log file only), so its lines cannot replay; kernel
lines may still flash briefly before Plymouth on slow boots.
Pattern-lock input stalls ~40 s after engage on the test card
(status/lockout are 0; cause under instrumentation — suspect the
client Process spawn or blank/wake path, both fast in isolation).
