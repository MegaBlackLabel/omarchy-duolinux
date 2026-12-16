# AGENTS.md — omarchy-duolinux

短い日本語まとめ: このリポジトリは Retroid Pocket Duo Lite で Omarchy（Hyprland）を SD 起動するための作業場所です。Android は内蔵 eMMC のまま、Linux は OpenABL 経由で SD から起動します。下画面キーボードは別リポジトリ [omarchy-duodeck](https://github.com/MegaBlackLabel/omarchy-duodeck) です。実機の ABL / eMMC（`mmcblk1`）への書き込み、および Hypr 設定・autostart・起動系の変更は、バックアップと復旧手段を確認したうえで、所有者（開発者）の明示許可が必要です。実施計画のチェックリストは `docs/implementation-plan.md`、ライブユーザー設定は `docs/live-user-config.md`、静音起動は `docs/quiet-boot.md` です。パスワード・鍵・トークンは書かないでください。

This file is for other agents (Claude Code, Codex, Cursor, etc.) continuing the project. Facts below are from this repo, the sibling duodeck repo, the 2026-12-06 live check, and the recorded work notes. Do not invent missing values.

## Goal

Run [Omarchy](https://github.com/omacom/omarchy) (Hyprland) on the **Retroid Pocket Duo Lite**, booted from a microSD card via OpenABL. Android on the internal eMMC is left untouched.

Hardware / compositor layout (live, confirmed 2026-12-06):

- Top screen **DSI-1**: 1080×1920 portrait, rotated in Hyprland (`transform` 1), scale 1.6.
- Bottom screen **DP-1**: physical 1280×960, logical 800×600, placed at `0,675`, scale 1.6, `transform` 0.
- Touch: `himax-touchscreen` → DSI-1, `generic-ft5x06-(a0)` → DP-1.
- Hyprland on the live device is 0.57.2 with Lua user config under `~/.config/hypr/`.
- Bottom-screen keyboard / pad: [omarchy-duodeck](https://github.com/MegaBlackLabel/omarchy-duodeck) (not wvkbd). The top-level README may still mention wvkbd as the earlier default.

The project is a fork of, and is built on, [duolinux](https://github.com/testyfishy/duolinux) by Arankesh Mahadevan (@testyfishy). Kernel / DTB / firmware / dual-panel / touch / Wi-Fi come from that work. Omarchy is by DHH. See `README.md` acknowledgements. License is GPL-3.0 following duolinux.

OpenABL itself is out of scope for agents: the owner handles OpenABL flashes. Boot menu: power off, hold **Vol−** and power on. Android: hold **Vol+** and power on.

## Repo map

This repository: https://github.com/MegaBlackLabel/omarchy-duolinux

| path | purpose |
| --- | --- |
| `AGENTS.md` | This handoff. |
| `docs/implementation-plan.md` | Japanese checkbox plan of what is done and what is not. Read it before starting work. |
| `docs/live-user-config.md` | How to install `overlay/alarm/` on a new image; enable rules; rollback. |
| `docs/quiet-boot.md` | Plymouth / cmdline / initrd quiet-boot, backups, rollback. |
| `docs/image-build-todo.md` | Items already on the live SD install that must be folded into the next image. |
| `overlay/alarm/` | Live **user** overlay (`alarm`): Hypr snippets, duodeck units/scripts, pro-audio persistence. |
| `scripts/quiet-boot/` | Quiet-boot scripts and the `omarchy-duo` Plymouth theme installer. |
| `scripts/quiet-fan/` | Quiet fan DTB source, apply/recovery notes, stock + quiet DTB artifacts. |
| `image-build/` | Stage B image build scripts, specs, historical plan/checklist, **system** overlay. See `image-build/README.md`. Large images stay on the box, not in git. |

Sibling repo: https://github.com/MegaBlackLabel/omarchy-duodeck

- On-screen keyboard + trackpad for the lower screen (GPUI layer-shell, virtual-keyboard, fcitx5 + Mozc candidate bar).
- Current `origin/main` at handoff: `3835b10` (“fix(deck): keep the workspace arrow icons inside the D-pad”, 2026-12-08).
- Live binary on the Duo (`~/.local/bin/duodeck`, 2026-12-08 14:05 JST) sha256 `c08ee2ae42df8cf25b283b78dfe3a832938b1be1c395320bd86fa1aba77dcd14` (2026-12-08 14:05 JST), cross-built on zx01 (`cargo build --release --target aarch64-unknown-linux-gnu -p duodeck`, 3m43s incremental), scp + `systemctl --user restart duodeck.service`. Units `duodeck.service` / `duodeck-watchdog.*`, launcher `duo-duodeck.sh`, log `~/duodeck.log`, layer namespace/app_id `duodeck` / `omarchy-duodeck`, config `~/.config/omarchy-duodeck/`. The previous lowerdeck app is kept as `.bak-rename` (binary/units/autostart/log).
- The duodeck binary is **not** shipped in omarchy-duolinux; build it from omarchy-duodeck and install to `~/.local/bin/duodeck`.

## Device access

Typical hop (dev host **zx01**, the developer's login — do **not** probe other usernames, zx01 has fail2ban):

```
ssh -o ConnectTimeout=60 zx01 'ssh -o BatchMode=yes alarm@100.73.141.10 bash -s' < script
```

- Duo Lite on Tailscale: `100.73.141.10` (hostname `duo-lite` / `duolite`). User `alarm`. `sudo -n` works on the live install.
- zx01 on Tailscale: `100.67.19.52`.
- LAN Wi-Fi fallback used in this project: `192.168.1.231`.
- USB gadget fallback: device `10.55.0.1`, PC side `10.55.0.2/24` (the Stage B image overlay’s sshd listens only on `10.55.0.1`; the live install also has Tailscale / Wi-Fi access).

These addresses are private LAN / tailnet only. Never add passwords, SSH private keys, API tokens, or `OPENCODE_GO_API_KEY` to the repo or to chat.

The owner often works from **k12**. A checkout for other agents was requested at `~/develop/omarchy-duolinux` on zx01. Confirm before writing anywhere else on zx01 or on macbook.

If a box → zx01 SSH hop is wedged, the box uses userspace tailscaled (`/home/box/tailscale/tailscaled --tun=userspace-networking` with state under `/home/box/tailscale-state/`). Restart that daemon only on the box, not on zx01, and only if needed.

## Build environment

Build on the Ubuntu dev host (**zx01**), not on the Duo. The Duo only
receives the finished binary.

- Installed 2026-12-07: `build-essential`, `pkg-config`, `gcc-aarch64-linux-gnu`,
  `g++-aarch64-linux-gnu`, and arm64 multiarch dev libs (wayland, xkbcommon /
  xkbcommon-x11, fontconfig, freetype, expat, X11 / xcb / xcursor / xrandr / xi /
  xinerama, drm, gbm, egl / gl, vulkan), plus rustup 1.100.0 with the
  `aarch64-unknown-linux-gnu` target. The arm64 packages come from
  `/etc/apt/sources.list.d/ubuntu-ports.sources` (`resolute`).
- Checkout: `~/develop/omarchy-duodeck`.
- Build:

  ```bash
  cd ~/develop/omarchy-duodeck
  unset RUSTUP_TOOLCHAIN   # an inherited 1.99.1 overrides rust-toolchain.toml
  export PKG_CONFIG_ALLOW_CROSS=1
  export PKG_CONFIG_LIBDIR=/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
  cargo test -p duodeck-core                                  # native, fast
  cargo build --release --target aarch64-unknown-linux-gnu -p duodeck
  ```

- Deploy:

  ```bash
  scp target/aarch64-unknown-linux-gnu/release/duodeck \
    alarm@100.73.141.10:~/.local/bin/duodeck
  ssh alarm@100.73.141.10 'systemctl --user restart duodeck.service'
  ```

- The rustup install in the Duo's home (`~/.cargo`, `~/.rustup`) is a fallback;
  prefer the dev host so the Duo's CPU stays free.

## Live config and rollback

User-side files and enable policy: `docs/live-user-config.md`.

Important live behaviour (do not “fix” this by enabling extra units unless asked):

- `duo-pin-dsi1.service` and `duo-alsa-route.service` are **enabled**.
- `duodeck.service` and `duodeck-watchdog.timer` stay **disabled** as unit files. Hyprland autostart runs `duo-duodeck.sh`, which starts `duodeck.service` (`Restart=always`) and the watchdog timer.

Rollback copies already on the live device (restore only with owner approval):

- Hypr: `~/.config/hypr/hyprland.lua.bak-menudp1`, `.bak-nowarp`; `duo-dsi1-menus.lua.bak-nowarp`; `autostart.lua.bak-wvkbd` (and `.bak-squeekboard`); `input.lua.bak-hidekey`, `.bak-hideontouch`.
- duodeck binaries: `~/.local/bin/duodeck.bak-pre-tapdrag`, `.bak-pre-restack`, `.bak-pre-heal`, `.bak-nowarp`, `.bak-restack-crash`, `.bak-before-this-deploy`; `duo-duodeck.sh.bak-menudp1`.
- Quiet boot / Plymouth: see `docs/quiet-boot.md` (`.bak-quietboot`, `.bak-boot2` / `boot3` / `boot4`, `/var/backups/omarchy-duolinux/`). Quick theme-only revert: set `Theme=omarchy` in `/etc/plymouth/plymouthd.conf`.
- Quiet fan: stock DTB is `…/sm6125-retroid-pocket-duo-lite.dtb.stock` on the FAT boot partition.

The old `~/.local/bin/duodeck.gz.part` transfer leftover is gone (verified 2026-12-08).

## Quiet boot

See `docs/quiet-boot.md` and `scripts/quiet-boot/`.

- Default BLS + extlinux cmdline includes `quiet splash logo.nologo loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0`. Keep the verbose boot entry. Keep `rdinit=/duo-init`; do **not** replace the duolinux initrd with a generic mkinitcpio Plymouth image.
- Plymouth theme `omarchy-duo` parks non-primary heads, preferring a portrait head (DSI-1) then largest area, and centres the logo on that head.
- Parking heads was not enough on this device’s DRM (shared sprite origin); the **DP-1 / `serial0-0` (panel-bottom) backlight is blanked** during the splash and restored after `plymouth quit`. Never write the top screen’s PWM backlight (`/sys/class/backlight/backlight`).
- Owner visually confirmed the bottom logo is gone (2026-12-06). Tux “penguins” are gone (`logo.nologo`).
- `duo-plymouth-hold` is `Type=simple` (2026-12-08). As a oneshot it blocked multi-user/graphical until its timeout, so uwsm’s 60 s `graphical.target` wait expired and Hyprland never started. It quits Plymouth on Hyprland’s instance dir (Plymouth must release DRM before Hyprland’s backend, or Hyprland aborts with `CBackend::create() failed`), then keeps the deck dark until duodeck's layer exists (`wayland-1` alone is too early) before restoring the bottom backlight. The last-resort restore timer skips while the hold is active.

## Safety rules

- **No ABL / OpenABL rewrite, and no eMMC (`mmcblk1`) writes**, without a confirmed backup, a recovery path, and **explicit owner approval**. Moving the install to eMMC would wipe Android. The owner handles OpenABL; agents do not flash it.
- **Ask before changing** Hyprland config, autostart, or boot files on the device, unless the owner already asked for that specific fix.
- Confirm before changing anything on **zx01** or **macbook**, except the zx01 path the owner already authorized.
- Do not guess usernames on zx01 (fail2ban).
- Do not touch eMMC even when an SD path looks similar (`mmcblk0` is the SD card: p1 `ROCKNIX` FAT `/boot`, p2 `STORAGE` root). Quiet-fan / quiet-boot writes, when approved, target the SD boot partition only.
- Never commit or print passwords, private keys, or API tokens. Default first-boot credentials are not recorded in this repo; the live `alarm` password was changed on first login.

## Lessons learned (do not regress)

- **Verify input fixes through the real compositor path.** Injecting events only into duodeck is not enough. Use a uinput virtual touchscreen mapped live to DP-1.
- **Omarchy Quickshell overlays** (`omarchy-keyboard-panel-dismiss`, `omarchy-menu`) open on the *focused* monitor. A pad tap can move focus to DP-1, so menus appear on the bottom screen and a dismiss layer can sit above duodeck (second tap closed the panel). Fixes: duodeck recreates its layer-shell role so it restacks above the dismiss layer; `duo-pin-dsi1.service` watches Hyprland `socket2` for `focusedmon>>DP-1` and refocuses DSI-1. In addition, `run_on_main` no longer sleeps a fixed 150 ms: it polls `hyprctl monitors -j` every 10 ms (max 300 ms) until the focused monitor is DSI-1 before dispatching the command, so a menu summoned right after a deck touch still opens on DSI-1.
- **Top-screen touch needs `transform = 1`.** Hyprland 0.57.2 maps touch to the monitor without the output transform, so DSI-1 taps landed unrotated (a slider tap at (900,194) arrived at (361,183)) and only dismissed panels. `hl.device({ name = "himax-touchscreen", output = "DSI-1", transform = 1 })` in `input.lua`; ft5x06 stays 0.
- **Directional focus stays on DSI-1.** `binds:window_direction_monitor_fallback=false` (user `bindings.lua`). With the default, L1 + D-pad (SUPER+arrows) falls through to DP-1 and `duo-pin-dsi1` pulls focus back, so the focus looks like it returns to the original window. Windows on the deck are therefore not reachable with directional focus.
- **`input:follow_mouse = 0`** (user `input.lua`). With `1`, after L1 + D-pad moves the focus the deck cursor still sits in the old window and the next pointer event re-focuses it, so the focus looks like it returns. Click/tap now focuses.
- **`cursor:no_warps = true`** is required. Refocusing DSI-1 otherwise warps the pointer to the monitor centre (`warp_on_monitor_change = 0` was not enough on Hyprland 0.57.2 for this focus path). It also disables warp-on-window-switch.
- **Wayland `Protocol error`:** duodeck could stay alive, spin (~60% CPU), and fill a log (~894 MB) with the layer gone. It must **exit on protocol/dispatch error**. `Restart=always` / `RestartSec=1` plus a 5 s watchdog bring it back.
- **The gamepad is a keyboard.** `duopad.service` reads the built-in gamepad and types Omarchy Pocket's chords: L1/R1 are the window/move layers, L1+R1 workspaces, plain buttons are keys, HOME is a held SUPER, BACK is Alt+Left. Pan uses the scrolling layout's colresize; "reopen" has no Omarchy equivalent (logged).
- **Bar taps need Qt's drag distance.** The Omarchy bar treated 4 logical px of finger drift as a reorder drag and swallowed the click (menus/audio opened inconsistently, worse near a window because off-bar taps hit it). Live fix: `scripts/omarchy/bar-touch-drag-threshold.sh` (PR #20316, 10 px), re-apply after omarchy upgrades. Verified with uinput: drift <=10 px opens, 11 px still drags.
- **Do not enable the session lock.** Quickshell's lock covers every output, so it sits above duodeck and the on-screen keyboard cannot reach the password field; the device had to be rebooted once. `omarchy-sleep-lock.service` is masked, `SUPER + CTRL + L` is unbound, and `duo-lid-close` does not lock. Re-enable only with a lock screen that has its own on-screen keyboard (or a hardware keyboard).
- **Lid close blanks both panels on AC.** The Duo's lid is the `gpio-keys-lid` switch (Omarchy's `Lid Switch` binds never fired). `duo-lid.lua` binds it to `duo-lid-close` / `duo-lid-open`, which only DPMS-disable/enable DSI-1 and DP-1 (no clamshell, no monitor reconfigure, no menu re-map). `/usr/share/omarchy/bin/omarchy-hw-external-monitors` is patched to skip `card0-DP-1` (the deck); otherwise the clamshell watcher disables DSI-1 and leaves DP-1 lit. `duo-pin-dsi1.sh` only closes a menu that landed on DP-1 and never re-summons it (close+summon used to loop forever) and refocuses DSI-1 every 2 s.
- **Two backlights.** The top (`/sys/class/backlight/backlight`) and the bottom (`serial0-0`) are independent; Omarchy drives only the top via `omarchy-hw-display`. `duo-brightness-link.service` mirrors the top percentage onto the bottom every 0.5 s (root service; the sysfs files are root-only) but skips while `/run/plymouth/pid` exists or `duo-plymouth-hold.service` is active — otherwise it lights the deck on Plymouth’s last frame (the logo).
- **Plymouth on this DRM:** parking a second head works under X11 fake multi-head, but not on the Duo panels. Blank the bottom backlight during splash instead. A missing `ScriptFile` (`omarchy.script`) once hid the logo on both screens; the installer must point at `omarchy-duo.script`.

## Open issues

See `docs/implementation-plan.md` and `docs/image-build-todo.md` for the full checkbox list. Highlights:

- Flash the rebuilt image to the live SD card and boot-test it with stage2 on real hardware (the 2026-12-10 rebuild is verified offline only), then rebuild from a v0.2.0+ duolinux ref image (kernel version auto-detected by `image-build/scripts/detect-kver.sh`).
- Hand-check drag-and-drop in a real app (file manager / browser) from the pad and the keys-view trackpad.
- voxtype 1.3.2 end-to-end verified 2026-12-08 (`audio.device=pipewire`, `whisper.language=ja`, `osd.enabled=false`); details in `docs/live-user-config.md`.
- Power saving: closed by the owner (2026-12-08, no items picked). Suspend draw measured below the noise floor (`docs/live-user-config.md`, Suspend power).
- duodeck: Hide key, SIGUSR1/SIGUSR2 show-hide, and theme hot-reload are implemented and verified on device (2026-12-06). Input-method-linked auto-show remains unimplemented (`omarchy-duodeck` `docs/STATUS.md`).

## Handoff convention

Work in Japanese with the owner unless they ask otherwise. Do not write to the Duo, zx01 (outside an authorized path), or this repo without a clear request. Prefer updating the repo to match the live device rather than overwriting live files with a stale overlay.
