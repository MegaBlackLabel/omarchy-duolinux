# Performance tuning (2026-12-12, test card)

Goal: make Omarchy feel snappy on the SM6125/Adreno 610 Duo Lite without
changing the look more than approved. Measured on the test card
(machine-id `20c6350160fe4c68af8a2ec846f0e4df`).

## Baseline findings

Already tuned before this round: Hyprland blur off, animations off,
idle CPU tiny (quickshell ~11 ticks/6s ≈ 1.8% of one core, Hyprland +1,
fcitx5 0), RAM 3.6Gi available with zram unused, thermals ≤51°C.

Suspects found: scale 1.6 fractional resampling every frame (fill-bound
GPU; rotated top panel can never direct-scanout), window shadows on,
shallow SD page cache (`vm.vfs_cache_pressure=100`, `swappiness=1`),
Quickshell bar always-on timers/widgets, duodeck idle ticks
(+10/6s at scale 1.6), `schedutil`/`simple_ondemand` ramp lag,
`direct_scanout=0`.

## Applied changes

1. **Text-size ceiling 20→26px**: `MAX=20`→`26` in
   `/usr/bin/omarchy-display-text-size` and monitor panel
   `textSizeStops` extended with 26
   (`/usr/share/omarchy/shell/plugins/panels/monitor/Panel.qml`).
   Both are packaged files (Omarchy updates may overwrite; re-apply via
   `scripts/tuning/install-tuning.sh`, patched CLI copy kept at
   `scripts/tuning/omarchy-display-text-size.patched`).
2. **Scale 1.6→1.0 both outputs** with text compensation:
   `monitors.lua` scales 1.0 (DP-1 position `0x675`→`0x1080`), panel
   saved settings updated (DP-1 matched by description
   `@@@ Bottom Screen`), `omarchy-display-text-size 26`
   (shell base-size 26, terminal 20pt), GTK text-scaling manually set
   to 2.6182 (CLI 26 quantizes to 24pt ≈ 2.18; 2.62 preserves the
   pre-change GTK physical size), duodeck `font-size=24.0` /
   `small-font-size=16.0` in `~/.config/omarchy-duodeck/config.toml`
   (32/22.4 first try was too big; owner-judged 24/16 pinned).
   Alacritty config created (`~/.config/alacritty/alacritty.toml`,
   size managed by the CLI: 20).
3. **Sysctl**: `/etc/sysctl.d/zz-duo-tuning.conf` —
   `vm.vfs_cache_pressure=50`, `vm.swappiness=10` (the `zz-` prefix sorts
   after `99-omarchy-sysctl.conf`, whose `swappiness=1` otherwise wins).
   Zram left at Omarchy's intentional `lzo-rle`
   (`/usr/lib/systemd/zram-generator.conf.d/90-omarchy.conf` wins over
   `/etc/systemd/zram-generator.conf`; lzo-rle is a deliberate latency
   choice there — a zstd override was tried and removed).
4. **Shadows off**: `decoration.shadow.enabled=false` in
   `~/.config/hypr/hyprland.lua` (mirrored in overlay snippet).
5. **Bar widgets removed**: `omarchy.weather`, `omarchy.elsewhen`,
   `omarchy.monitor` dropped from `~/.config/omarchy/shell.json`.
   (The mirrored `shell.json` also carries the owner's earlier clock
   format change `dddd h:mm:ss AP` — pre-existing device drift, kept.)
6. **Governor switching, default performance**: duodeck's internal
   GPUI Settings gained a Power tab (Performance/Balanced/Powersave,
   replacing the retired `duo.settings` QML plugin) calling
   `~/.local/bin/duo-governor-config`, which writes
   `~/.local/state/omarchy/governor-mode` and restarts
   `duo-governor.service` (root oneshot via polkit rule
   `/etc/polkit-1/rules.d/49-duo-governor.rules`; applies CPU
   governor + GPU devfreq governor). Boot default = `performance`
   (service `WantedBy=multi-user.target`; state file default).
   Note: `systemctl start` on a `RemainAfterExit` oneshot is a no-op —
   the helper must use `restart`. A `.path` unit was tried first and
   would not fire on this image; polkit+restart replaced it.
7. **duodeck idle audit (no code change)**: all `cx.notify()` sources
   are already change-gated (legend compare-in-task, theme poll
   conditional, watcher-deduped status). Residual idle ≈ +7–11
   ticks/6s ≈ 11 voluntary wakeups/s (100ms legend poll + 1s theme
   update) — accepted; GPUI framework wakeups are the floor.
8. **direct_scanout**: enabled live only for the A/B
   (`hyprctl eval` → =1 during test; currently **off** after reboot,
   `getoption` = 0). Persisting waits for owner visual verdict
   on DP-1 fullscreen apps (DSI-1 rotation makes it ineligible there).

## Incident during rollout (fixed)

First governor UI build looped: `govProc.onExited` called
`reloadGov()`, which re-ran the get — an infinite spawn loop pinning
quickshell's main thread (+120 ticks/6s). Diagnosed via per-thread
deltas + spawn counting; fixed by removing the reload from
`onExited` (mirrors the existing cfgProc pattern). Settled QS idle
after fix: +23 ticks/6s (vs +11 pre-change baseline at scale 1.6).

## Post-boot verification (2026-12-12)

- `systemd-analyze time`: 30.870s total (graphical 23.679s userspace).
- Monitors scale 1/1, DP-1 at 0x1080; shadow false; base-size 26;
  GTK factor 2.6182; terminal size 20.
- Governors at boot: performance/performance (after enabling the
  service; toggle round-trip verified all three modes).
- Idle deltas (6s): quickshell +23, Hyprland +6, duodeck +7, fcitx5 0.
- 0 failed units; duodeck layer mapped on DP-1; Wi-Fi connected.

## Rollback

- Device snapshot: `~/tuning-snap-20261212-180537/` (home configs,
  duo.settings plugin, packaged CLI/Panel copies, state.txt).
- Root installs: `/var/backups/omarchy-duolinux/tuning-20261212-180948/`
  and `...-181442/` plus `*.bak-tuning` sidecars next to patched files.
- Restore home configs from the snapshot, restore packaged files from
  backups, `gsettings set ... text-scaling-factor 1.6364`,
  `omarchy-display-text-size 16`, remove governor units/rule +
  `daemon-reload`, reboot.
- Repo sources: `scripts/tuning/` (install script, units, helpers),
  overlay mirrors under `overlay/alarm/`.

## Stick mouse (duopad relative pointer, 2026-12-12)

The left stick used to move the cursor via libinput's absolute joystick
emulation: deflection mapped to screen position, so releasing the stick
snapped the cursor back to screen center, and movement felt instant/fast.
Now duopad implements the stick itself as a relative mouse:

- duopad reads `ABS_X/Y` (±850) from event6, applies deadzone (0.15) and
  an expo curve (`stick_norm`), emits `REL_X/Y` at up to
  `STICK_MAX_SPEED` (520px/s nominal; ~640px/s measured with Hyprland's
  default accel) on a **separate** uinput pointer device
  (`duopad-pointer`). A combined key+rel uinput device is classified
  keyboard-only by udev/libinput (REL motion goes nowhere), and udev
  tags a mouse only when `BTN_LEFT` exists — both bits are set on the
  pointer device (never emitted).
- `/etc/udev/rules.d/99-duo-ignore-gamepad.rules`
  (`LIBINPUT_IGNORE_DEVICE=1` for the gamepad) stops Hyprland/libinput
  from also emulating an absolute pointer from the same stick.
  `hl.device({disabled})` did not remove the device on this image
  (and an `enabled=false` attempt produced a config-error overlay);
  the udev rule is the reliable switch. Buttons are unaffected
  (duopad reads evdev directly).

Verified by cursorpos sampling: held deflection moves at a steady rate,
release leaves the cursor where it is (no snap-back). Rollback: remove
the udev rule + reboot, restore duopad from git.

## Duo Settings tab redesign (2026-12-12, later)

`SettingsView.qml` restructured into icon-only tabs (Lucide picked from
lucide.dev, bundled as SVGs in the plugin's `icons/` dir, tinted via
`MultiEffect`): Lock (summaries + detail controls inline), Pattern Lock
(pattern pad), Performance (governor), Factory Reset, Shortcuts
(`DesktopEntries` catalog + pin toggles via `duo-pins-config`, shared
`pinned.toml`), Button Settings (per-layer hardware-key editor via
`duo-buttons-config` writing `~/.config/duopad/buttons.json`; duopad
reloads live on mtime change — preset catalog in the helper, no combo
capture in v1). Deck gear now opens Duo Settings
(`duo-settings toggle` IPC); the `omarchy_shell` default switched to
`qs ipc --pid $(pgrep -x quickshell)` after dead QS instance registry
entries broke `-p` config selection (all `{shell}` commands benefit).
The deck `+` picker sheet was removed entirely (pinned tiles remain;
pinning is Settings-only now).
