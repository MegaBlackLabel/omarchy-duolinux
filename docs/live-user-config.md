# Live user-side config (alarm)

Files under `overlay/alarm/` reproduce today's Duo Lite user configuration
on a new image. They are the copies shipped in
[omarchy-duodeck](https://github.com/MegaBlackLabel/omarchy-duodeck)
(`e92a7bf` and later) plus the Hypr input / autostart / voxtype notes and
the pro-audio persistence files from the live install. No secrets or models
are included. `asound.state` is mixer routing only (no passwords or keys).

Install as user `alarm` (paths in the units are hardcoded to `/home/alarm`).

## Copy

```
install -m 0755 overlay/alarm/.local/bin/* ~/.local/bin/
install -m 0644 overlay/alarm/.config/hypr/duo-dsi1-menus.lua \
  overlay/alarm/.config/hypr/input.lua ~/.config/hypr/
install -m 0644 overlay/alarm/.config/systemd/user/*.service \
  overlay/alarm/.config/systemd/user/*.timer ~/.config/systemd/user/
ln -sfn /dev/null ~/.config/systemd/user/omarchy-sleep-lock.service
install -d ~/.config/systemd/user/default.target.wants \
  ~/.config/systemd/user/graphical-session.target.wants
ln -sfn /home/alarm/.config/systemd/user/duo-alsa-route.service \
  ~/.config/systemd/user/default.target.wants/duo-alsa-route.service
ln -sfn /home/alarm/.config/systemd/user/duo-sleep-lock.service \
  ~/.config/systemd/user/graphical-session.target.wants/duo-sleep-lock.service
install -D -m 0644 overlay/alarm/.config/wireplumber/wireplumber.conf.d/50-duo-lite-audio.conf \
  ~/.config/wireplumber/wireplumber.conf.d/50-duo-lite-audio.conf
install -D -m 0644 overlay/alarm/.config/alsa/asound.state \
  ~/.config/alsa/asound.state
install -D -m 0644 overlay/alarm/.config/omarchy/shell.toml \
  ~/.config/omarchy/shell.toml
install -D -m 0644 /dev/null ~/.local/state/omarchy/indicators/stay-awake
install -D -m 0644 overlay/alarm/.config/omarchy-duodeck/config.toml \
  ~/.config/omarchy-duodeck/config.toml
```

`~/.config/omarchy/shell.toml` is the user override that survives theme
switches; the overlay ships `[font] base-size = 16` (Omarchy's default is
12). If the image already has settings in that file, merge the `[font]`
section instead of overwriting. To scale GTK apps and terminals to match,
run once:

```
omarchy-display-text-size 16   # shell + GTK scaling + terminal point size
```

(`omarchy-display-text-size reset` returns everything to 12px.)

The shell's stay-awake (idle-lock override) ships **enabled** in the
overlay: the empty marker file
`~/.local/state/omarchy/indicators/stay-awake` makes the idle service
report `stayAwake=true`, so the mug indicator stays visible left of the
bar clock (hover/long-press reveals the other inactive indicators).
While it exists, idle screensaver and lock timers do not fire. Delete
the file (or tap the mug) to re-enable idle locking; the shell watches
the directory and applies the change live.

Duodeck ships with `terminal = "alacritty"` in
`~/.config/omarchy-duodeck/config.toml`: the upstream default
`omarchy-launch-terminal` routes through `uwsm-app`, whose daemon
handshake costs ~0.8s warm (up to its 10s pipe timeout cold) on the Duo,
while direct `alacritty` launches avoid it. Merge the `terminal` key
into an existing config.toml instead of overwriting user font settings.

GTK text scaling ships as a **system** dconf default
(`text-scaling-factor=1.5` in `/etc/dconf/db/local.d/00-duo-desktop`,
compiled by `dconf update` during image build), so fresh installs get
it without per-user `gsettings` writes. It scales GTK apps only (the
Omarchy bar has its own font sizing and is unaffected). On an existing
install, apply manually once:

```
gsettings set org.gnome.desktop.interface text-scaling-factor 1.5
```

Do **not** replace the whole Omarchy `hyprland.lua` or `autostart.lua`. Append:

- `require("hypr.duo-dsi1-menus")` at the end of `~/.config/hypr/hyprland.lua`
  (see `overlay/alarm/.config/hypr/hyprland.lua.snippet`).
- `o.launch_on_start("/home/alarm/.local/bin/duo-duodeck.sh")` in
  `~/.config/hypr/autostart.lua` (see the matching snippet). The previous
  wvkbd autostart is saved on the live system as `autostart.lua.bak-wvkbd`.

`overlay/alarm/.config/hypr/input.lua` is the Duo personal override file
loaded by `require("hypr.input")`. If the image already has an `input.lua`
with other overrides, merge these blocks instead of overwriting:

```
-- Duo Lite: tie each touch panel to its screen
hl.device({ name = "himax-touchscreen", output = "DSI-1" })
hl.device({ name = "generic-ft5x06-(a0)", output = "DP-1" })

hl.config({
  cursor = {
    hide_on_touch = false,
    hide_on_key_press = false,
  },
})
```

## User units

`duo-pin-dsi1.service` and `duo-alsa-route.service` are enabled (the latter
via `default.target.wants`, as on the live install). Linger is not required
if autologin starts a graphical session:

```
systemctl --user daemon-reload
systemctl --user enable --now duo-pin-dsi1.service duo-alsa-route.service
```

Do **not** enable `duodeck.service` or `duodeck-watchdog.timer`. On the
live system both stay disabled as unit files. Hyprland autostart runs
`duo-duodeck.sh`, which starts `duodeck.service` (`Restart=always`) and
then `duodeck-watchdog.timer` (and will also start `duo-pin-dsi1.service`
if it is not already up).

The duodeck binary itself comes from the omarchy-duodeck build, not this
repo. Install it to `~/.local/bin/duodeck`.

## Pro-audio persistence

The built-in card (`alsa_card.platform-sound` / RetroidPocketDuoLite) must
stay on the `pro-audio` profile with S16LE / 48 kHz on the speaker playback
node (`pro-output-0`, 2ch) and the DMIC capture node (`pro-input-2`, 1ch).
Without that, PipeWire negotiates S24 packing that this card quantizes badly.

Live paths (mirrored under `overlay/alarm/`):

- `~/.config/wireplumber/wireplumber.conf.d/50-duo-lite-audio.conf` — forces
  `device.profile = "pro-audio"` and the format / rate / channel counts.
- `~/.local/bin/duo-alsa-route.sh` and
  `~/.config/systemd/user/duo-alsa-route.service` (WantedBy=`default.target`,
  enabled). After WirePlumber is up, the unit restores
  `~/.config/alsa/asound.state` and re-applies the profile / default
  sink and source.
- `~/.config/alsa/asound.state` — user-scope mixer routes. Do **not**
  overwrite `/var/lib/alsa/asound.state`; the system `alsa-restore` unit
  still owns that file.

## Touch mapping (top screen rotation)

DSI-1 is rotated (`transform = 1`, 1200x675 logical on the 1080x1920 panel).
Hyprland 0.57.2 maps touch coordinates to the monitor **without applying the
output transform**, so top-screen taps used to land unrotated: a tap on the
audio panel's slider at logical (900,194) was received as (361,183) — outside
the card — and merely dismissed the panel.

`~/.config/hypr/input.lua` now pins the per-device rotation:

```lua
hl.device({ name = "himax-touchscreen", output = "DSI-1", transform = 1 })
```

`transform = 1` is the libinput calibration matrix `(x, y) -> (1 - y, x)`
(`InputManager.hpp` MATRICES), which matches the display rotation. Verified
with a virtual touch device carrying the same calibration: injecting the raw
point at (301, 272) per mille landed on the slider at (874, 203) and changed
the volume. The bottom screen's ft5x06 keeps the default (0).

Reload applies it: `hyprctl reload`. Rollback:
`~/.config/hypr/input.lua.bak-touchtransform`.

## Voxtype (dictation)

voxtype is optional (AUR / CPU build + a model). The live install runs
`voxtype 1.3.2` with `ggml-tiny.bin` (`voxtype` user service, hotkeys disabled;
Hyprland owns the keys). Live settings that were needed to make it work:

```
voxtype config set audio.device pipewire   # ALSA "default" is rejected: "requested stream type is not supported"
voxtype config set whisper.language ja      # auto-detected ru from quiet/echoey audio
voxtype config set osd.enabled false        # OSD would cover a panel
```

- `device = "pipewire"` is cpal's PipeWire device (it opens the default source).
  `plughw:…` / `sysdefault` names are not found; only `pipewire` is accepted.
- Output mode `type` uses `wtype`; it needs a UTF-8 locale (`LANG=ja_JP.UTF-8`
  is set in the systemd user environment). Without it, Japanese text fails with
  `Failed to deencode input argv`.
- End-to-end verified 2026-12-08: a 16 kHz WAV was fed into a null sink +
  remap source set as the default source with `wpctl set-default`, the daemon
  recorded it, whisper transcribed it, and `wtype` typed the text into a focused
  terminal (Return to flush). The `tiny` model makes occasional kanji slips
  (`便当生` for `弁当制`, `半倍` for `販売`); use `whisper.model small` if accuracy
  matters more than CPU time.
- Default source must be restored after such a test
  (`wpctl set-default 43` = `alsa_input.platform-sound.pro-input-2`); the live
  state was restored.

Do not copy a live voxtype config into the image (it may contain machine-local
paths). The model file is not shipped here.

## Two backlights (brightness link)

The Duo Lite has two independent backlights: the top panel's platform PWM
(`/sys/class/backlight/backlight`) and the bottom panel's
`/sys/class/backlight/serial0-0`. Omarchy's brightness keys and panels drive
only the device that `omarchy-hw-display` picks (the top), so the bottom stayed
at its own level.

`duo-brightness-link.service` keeps them at the same percentage: it polls the
top's `brightness` every 0.5 s and writes the matching value to the bottom,
re-asserting after boot if the Plymouth restore wrote the bottom last.

```
sudo install -m755 duo-brightness-link /usr/local/bin/duo-brightness-link
sudo install -m644 duo-brightness-link.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now duo-brightness-link
```

Files: `image-build/overlay/usr/local/bin/duo-brightness-link` and
`image-build/overlay/etc/systemd/system/duo-brightness-link.service`.
Verified 2026-12-08: setting the top to 50% gave top 128/255 and bottom
128/255; back to 21% gave both 54/255. The owner also confirmed the brightness
keys now move both screens together.

Audit 2026-12-11: the unit was found disabled/inactive (brightness link
off); re-enabled the same day (`enabled` + `active`, percentages match).

## Omarchy bar touch taps

The bar's drag gestures used a 4 logical px threshold, so a finger tap that
drifted a few pixels became a reorder/bar-move drag and the click was dropped
(omarchy issue #20310). The live Bar.qml now uses Qt's platform drag distance
(10 px) instead, from the upstream fix PR #20316:

```
scripts/omarchy/bar-touch-drag-threshold.sh   # sudo; applies both lines
omarchy-restart-shell
```

Measured on the Duo with a uinput virtual touchscreen on the audio icon: before
the patch a tap drifting 8x3 px (Manhattan 11) never opened the panel (4/4
swallowed), a 2x1 px drift did; after the patch drift up to 10 px opens and
11 px still counts as a deliberate drag.

`/usr/share/omarchy/shell/plugins/bar/Bar.qml` is owned by the `omarchy`
package, so an upgrade that ships that file reverts the patch. Re-run the
script after omarchy upgrades (and include it in the image build). Backup:
`/var/backups/omarchy-duolinux/Bar.qml.bak-pre-touchdrag`.

## Lid close on AC

The Duo's lid switch is the input device `gpio-keys-lid`, not the `Lid Switch`
name Omarchy's default binds use, so those binds never fired here. On top of
that, `omarchy-hw-external-monitors` counted the deck (DRM `card0-DP-1`) as an
external monitor, so the clamshell watcher disabled DSI-1 on lid close, left
DP-1 lit, and reconfigured Hyprland; Quickshell then re-mapped any open menu on
the deck (the flicker).

Live state:

- `/usr/share/omarchy/bin/omarchy-hw-external-monitors` is patched to skip the
  deck as well as the panel connectors (backup `.bak-duo`):

  ```bash
  [[ $status =~ -DP-1/status$ ]] && continue  # Duo: DP-1 is the built-in lower deck
  ```

  Re-apply it after an Omarchy update.
- `~/.config/hypr/duo-lid.lua` (required by `hyprland.lua`) unbinds Omarchy's
  lid keys and binds the real switch:
  `switch:on:gpio-keys-lid` -> `duo-lid-close`, `switch:off:gpio-keys-lid` ->
  `duo-lid-open`. If the kernel ever reports a different switch name, read it
  from `hyprctl devices -j | jq .switches` and update the file.
- `duo-lid-close` locks the session (`omarchy-system-lock`) before blanking, so
  the sleep-lock hook no longer reports an unlocked suspend, then DPMS-disables
  DSI-1 and DP-1. `duo-lid-open` DPMS-enables both.
  They do not call Omarchy's lid or clamshell scripts, so no monitor
  reconfigure and no menu re-map. Open also refocuses DSI-1 after 1 s and both
  scripts log to `~/duo-lid.log`.
- `duo-pin-dsi1.sh` no longer re-summons a menu that landed on DP-1 (the old
  close+summon re-fired its own handler and flapped forever) and pulls focus
  back to DSI-1 every 2 s as a safety net.

## Power button

Omarchy ships `XF86PowerOff` bound to the system menu, and logind is configured
with `HandlePowerKey=ignore` (`/etc/systemd/logind.conf.d/10-ignore-power-button.conf`).
The user config rebinds it to suspend in `~/.config/hypr/bindings.lua`:

```lua
o.rebind("XF86PowerOff", "Suspend (battery)", "/home/alarm/.local/bin/duo-power-button", { locked = true })
```

`duo-power-button` is now a blank/wake toggle: the first press blanks the
display and arms a `duo-blank-suspend` timer (default 300 s, `suspend_after`
in `~/.config/duo/lock.conf`), the second press wakes and cancels it. It does
not lock by itself. The sleep/startup lock is separate.

The 1 s logind override (`45-inhibit-delay-fast.conf`) was removed: it made
`omarchy-system-sleep-lock` derive a 0 ms budget, so the session slept without
a secure lock. The vendor `20-inhibit-delay.conf` (15 s) applies; the sleep
lock secures well inside it.

`-i` skips logind's delay inhibitors. NetworkManager holds one while it
deactivates Wi-Fi, which took ~3.4 s on the live device (`Suspending...` at
15:46:26.696, wlan0 disconnected 15:46:30.093), and logind waited for it
(`InhibitDelayMaxUSec` is 15 s). NetworkManager is frozen mid-deactivation and
reconnects on resume. The lid path still goes through logind and keeps that
wait.

## Lock screen / session lock

Quickshell's session lock is unusable on the Duo: the lock surface covers every
output, so it sits above duodeck's layer and the on-screen keyboard never
receives the taps. There is no hardware keyboard, so the password field cannot
be filled and the device has to be rebooted (once, `omarchy-system-lock` +
suspend left it stuck). Locking is therefore off:

- `omarchy-sleep-lock.service` (upstream, dbus-monitor based) is masked
  (overlay symlink to `/dev/null`): on dbus-broker its PrepareForSleep
  signals never arrive. Suspend/resume locking is provided by
  `duo-sleep-lock.service` (gdbus monitor + delay inhibitor; see
  `docs/pattern-lock.md`), and resume shows the `duo.lock` pattern lock
  (the clone replaces `omarchy.lock`).
- Idle locking is off: `~/.config/omarchy/shell.json` has
  `"idle": {"lock": 0, "screensaver": 0}`. Killing quickshell does
  **not** unlock an active session lock (Hyprland keeps it); only a reboot
  clears it.
- `hl.unbind("SUPER + CTRL + L")` belongs in `~/.config/hypr/bindings.lua`
  (see the snippet). An Omarchy update reset the live `bindings.lua` to
  the stock template (2026-12-11 audit); the snippet was re-merged the
  same day (backup `bindings.lua.bak-pre-restore`) and verified via
  `hyprctl binds` (XF86PowerOff → duo-power-button, locked; fallback
  option false). Re-merge after Omarchy updates that rewrite the file.
- `duo-lid-close` does not call `omarchy-system-lock`.
- The PAM file from the earlier `omarchy-apply-lock` run
  (`/etc/pam.d/omarchy-lock-password`) is still valid; locking can be
  re-enabled if a lock screen with its own on-screen keyboard (or a hardware
  keyboard) is added.

## Suspend power

`duo-suspend-measure` (in the user overlay) samples `charge_now`/`voltage_now`
from `/sys/class/power_supply/battery`, runs `sudo rtcwake -m mem -s N`, then
integrates the active drain for a settle window so the suspend part can be
subtracted:

```
duo-suspend-measure 1800 180   # 30 min sleep, 3 min settle
```

Measured 2026-12-08 (battery, `mem_sleep=deep`, 27.6 Wh pack): 1800 s sleep +
180 s settle gave `total_drop=25763 uAh`, `active_drop=27178 uAh`, so the
suspend drop was -1415 uAh — below the noise floor, an upper bound of about
12 mW (≈1 %/day worst case). The fuel gauge does not update during S3, so the
total is only visible after the resume settle; short tests show 0. Wake
sources during the test were the lid switch and the RTC only; WoWLAN is
disabled (`iw phy0 wowlan show`) and hci0 has no `power/wakeup`, so Wi-Fi and
Bluetooth cannot wake the machine (NetworkManager deactivates wlan0 on a real
suspend anyway).
- Charge limit (Omarchy battery panel, 80% cap): UPower 1.91 only reports
  charge-threshold support when the udev property `CHARGE_LIMIT` is set;
  the stock hwdb wildcard `battery:*:*:dmi:*` never matches this ARM
  device (no DMI modalias), so the panel always failed. The image ships
  `/etc/udev/rules.d/99-duo-battery-charge-limit.rules`
  (`ENV{CHARGE_LIMIT}="75,80"` for the qcom-pmi632 battery); live install:
  `install -m644` + `udevadm control --reload-rules` + trigger the battery
  device + restart upower. Verify with
  `scripts/test-duo-battery-charge-limit.sh` (on-device; ends with the
  limit enabled at 80%).

## Focus and the cursor

`input:follow_mouse = 0` (`~/.config/hypr/input.lua`). With the default `1`,
L1 + D-pad moves the keyboard focus, but the cursor still sits in the window
you left; the next pointer event from the deck re-focuses that window, so the
focus looks like it returned to the original one. Hover no longer focuses;
a click/tap does.

## Gamepad (Omarchy Pocket chords)

The Duo Lite's built-in gamepad (`Retroid Pocket Duo Lite Gamepad`, rsinput)
follows Omarchy Pocket's chord table. `duopad` reads it and types the Omarchy
keys through a uinput keyboard (`duopad`), so the gamepad acts like a
keyboard+SUPER on the desktop:

| Held | D-pad | A | B | X | Y | START | SELECT | L2 / R2 |
|---|---|---|---|---|---|---|---|---|
| none | arrows | Enter | Backspace | Tab | Space | Escape | SUPER+K | prev / next workspace |
| L1 | SUPER+arrows (focus) | SUPER+Space (menu) | SUPER+W (close) | SUPER+F (full) | SUPER+J (split) | SUPER+L (layout) | SUPER+K (keys) | shrink / grow |
| R1 | SUPER+Shift+arrows (swap) | SUPER+Shift+Return (new) | reopen (no Omarchy equivalent, logged) | SUPER+Alt+F (maximize) | swapsplit (layout) | `omarchy-theme-bg-next` | SUPER+Shift+Space (bar) | scrolling colresize |
| L1+R1 | ←/→ workspace, ↑/↓ carry the window | | | | | | | |

L1 + D-pad is `movefocus`, and `binds:window_direction_monitor_fallback` is
set to `false` in `~/.config/hypr/bindings.lua`: with the default `true`, a
direction with no window left on DSI-1 falls through to the deck, and the
DSI-1 focus pin pulls the focus back, which looked like the focus returning to
the original window. Directional focus now stays on the top screen; a window
on the deck is not reachable with L1 + D-pad.

`HOME` is a held SUPER (left meta); combine it with the plain keys for
Omarchy's binds (HOME+Space menu, HOME+Return terminal, HOME+F fullscreen…).
`BACK` sends Alt+Left (browser/file back).

Unit: `~/.config/systemd/user/duopad.service` (`systemctl --user enable --now
duopad`). Files: `overlay/alarm/.local/bin/duopad`, the unit above.
Verified 2026-12-08: every gamepad button/axis reports on event4; a virtual
gamepad test instance (L1+A) opened Omarchy's menu through the daemon.

## Rollback (live)

- Menus / pin: restore `~/.config/hypr/hyprland.lua.bak-menudp1` (or
  `.bak-nowarp`) and remove `duo-dsi1-menus.lua`.
  `systemctl --user disable --now duo-pin-dsi1.service`
  (`duodeck-watchdog.timer` is not enabled; stop it if it is running).
- Autostart: `cp ~/.config/hypr/autostart.lua.bak-wvkbd ~/.config/hypr/autostart.lua`
  then `systemctl --user stop duodeck.service duodeck-watchdog.timer` and
  `~/.local/bin/duo-osk.sh`.
- Audio: remove `~/.config/wireplumber/wireplumber.conf.d/50-duo-lite-audio.conf`,
  `systemctl --user disable --now duo-alsa-route.service`, then
  `pactl set-card-profile alsa_card.platform-sound off`.
