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
- [ ] Pad: two-finger tap = right click; two ways to drag; three-finger
  swipe = scroll. Real drag-and-drop in a file manager / browser still
  needs a visual check.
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
- [ ] 16px text: ship `overlay/alarm/.config/omarchy/shell.toml` (`[font] base-size = 16`) and run `omarchy-display-text-size 16` once in the image (shell + GTK + terminals).
- [ ] Keep the keyboard-panel dismiss twin off DP-1 (`scripts/omarchy/keyboard-panel-no-deck-dismiss.sh`, then `omarchy-restart-shell`), otherwise opening a bar panel restacks duodeck and blinks the deck.
- Lock screen: `overlay/alarm/.local/share/duo-lock` ships `Service.qml`/`PatternView.qml` + `install-duo-lock.sh`; `duo-lock-install` (autostart) sets up the clone. `overlay/alarm/.config/omarchy/shell.json` carries `plugins: [duo.lock]`, `disabledPlugins: [omarchy.lock]`, `idle: {lock:0, screensaver:0}`.
- Lock screen: pattern pad on DP-1 (`duo.lock` clone + `tools/pattern-view`), password on DSI-1. `"idle": {"lock": 0, "screensaver": 0}`; startup lock via `duo-lock-at-start`; `omarchy-sleep-lock.service` enabled for resume-from-suspend. Power button `duo-power-button`: first press blanks and arms a 5-minute suspend (`duo-blank-suspend.timer`), second press wakes; suspend resume shows the lock. TODO: make the suspend delay a setting.

- [x] First boot without a keyboard (2026-12-10 boot test): no `chage -d 0`
  forced password change (it dead-ends the Duo at a tty prompt; the password
  is set by provisioning/OSK later), the bundled background-only
  `omarchy-duo` Plymouth theme ships so the stock Arch logo never shows
  (stage2 replaces it with the real theme), and `$WORK/authorized_keys`
  (owner public key, not committed) is installed for SSH-only access.

Post-stage2 steps (run on the booted new image, not part of the Stage B build):
- `scripts/omarchy/bar-touch-drag-threshold.sh`, then `omarchy-restart-shell`.
- `scripts/omarchy/keyboard-panel-no-deck-dismiss.sh`, then `omarchy-restart-shell`.
- `omarchy-display-text-size 16` once (the `shell.toml` already ships in the overlay).
- Real-app drag-and-drop visual check from the pad (duodeck gestures are folded in).

Upstream candidates not folded in (checked 2026-12-10): testyfishy/duolinux has
moved 70 commits past v0.1.0 (Mesa a610 26.3.1 stack, kernel 7.2.11-nf-va48,
GPU unlock patches). No newer SD image is published, the DTB did not change
upstream (the quiet-fan DTB stays valid), and the kernel change needs a full
kernel rebuild, so all three are deferred to a separate follow-up.

2026-12-10 rebuild: `alarm-duolite-sd.img` (sha256
`f8f52bd05b4d336aac9c9a09f5600b4cbaff084569fba1c5d757b78a1d40f3c6` (first-boot fix rebuild)) built on zx01
under `~/duolite-sd/work/`, flashed to the test SD card only and verified
offline. Booting it and running stage2 are still pending.

Post-stage2 hardware note (2026-12-11): ALARM extra hyprland 0.57.2-4 kills
duodeck on layer-shell restack (protocol error on recreated surface); the
omarchy repo hyprland 0.57.2-12.1 does not. The omarchy build needs
libhyprgraphics.so=6-64, but ALARM extra ships 0.8.0 (so=7). Workaround
used on the test card: build hyprgraphics v0.7.0 from source (CMake),
package it as `libhyprgraphics-so6` providing `hyprgraphics` and
`libhyprgraphics.so=6-64`, remove hyprland from IgnorePkg, then install
omarchy hyprland. Fold this into stage2 before the next fresh install;
until then stage2's extra/hyprland pin produces the crash-prone build.
