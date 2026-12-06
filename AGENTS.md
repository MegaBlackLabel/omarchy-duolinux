# AGENTS.md — omarchy-duolite

短い日本語まとめ: このリポジトリは Retroid Pocket Duo Lite で Omarchy（Hyprland）を SD 起動するための作業場所です。Android は内蔵 eMMC のまま、Linux は OpenABL 経由で SD から起動します。下画面キーボードは別リポジトリ [omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck) です。実機の ABL / eMMC（`mmcblk1`）への書き込み、および Hypr 設定・autostart・起動系の変更は、バックアップと復旧手段を確認したうえで、所有者（れいなさん）の明示許可が必要です。実施計画のチェックリストは `docs/implementation-plan.md`、ライブユーザー設定は `docs/live-user-config.md`、静音起動は `docs/quiet-boot.md` です。パスワード・鍵・トークンは書かないでください。

This file is for other agents (Claude Code, Codex, Cursor, etc.) continuing the project. Facts below are from this repo, the sibling lowerdeck repo, the 2026-12-06 live check, and the recorded work notes. Do not invent missing values.

## Goal

Run [Omarchy](https://github.com/omacom/omarchy) (Hyprland) on the **Retroid Pocket Duo Lite**, booted from a microSD card via OpenABL. Android on the internal eMMC is left untouched.

Hardware / compositor layout (live, confirmed 2026-12-06):

- Top screen **DSI-1**: 1080×1920 portrait, rotated in Hyprland (`transform` 1), scale 1.6.
- Bottom screen **DP-1**: physical 1280×960, logical 800×600, placed at `0,675`, scale 1.6, `transform` 0.
- Touch: `himax-touchscreen` → DSI-1, `generic-ft5x06-(a0)` → DP-1.
- Hyprland on the live device is 0.57.2 with Lua user config under `~/.config/hypr/`.
- Bottom-screen keyboard / pad: [omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck) (not wvkbd). The top-level README may still mention wvkbd as the earlier default.

The project is a fork of, and is built on, [duolinux](https://github.com/testyfishy/duolinux) by Arankesh Mahadevan (@testyfishy). Kernel / DTB / firmware / dual-panel / touch / Wi-Fi come from that work. Omarchy is by DHH. See `README.md` acknowledgements. License is GPL-3.0 following duolinux.

OpenABL itself is out of scope for agents: the owner handles OpenABL flashes. Boot menu: power off, hold **Vol−** and power on. Android: hold **Vol+** and power on.

## Repo map

This repository: https://github.com/MegaBlackLabel/omarchy-duolite

| path | purpose |
| --- | --- |
| `AGENTS.md` | This handoff. |
| `docs/implementation-plan.md` | Japanese checkbox plan of what is done and what is not. Read it before starting work. |
| `docs/live-user-config.md` | How to install `overlay/alarm/` on a new image; enable rules; rollback. |
| `docs/quiet-boot.md` | Plymouth / cmdline / initrd quiet-boot, backups, rollback. |
| `docs/image-build-todo.md` | Items already on the live SD install that must be folded into the next image. |
| `overlay/alarm/` | Live **user** overlay (`alarm`): Hypr snippets, lowerdeck units/scripts, pro-audio persistence. |
| `scripts/quiet-boot/` | Quiet-boot scripts and the `omarchy-duo` Plymouth theme installer. |
| `scripts/quiet-fan/` | Quiet fan DTB source, apply/recovery notes, stock + quiet DTB artifacts. |
| `image-build/` | Stage B image build scripts, specs, historical plan/checklist, **system** overlay. See `image-build/README.md`. Large images stay on the box, not in git. |

Sibling repo: https://github.com/MegaBlackLabel/omarchy-lowerdeck

- On-screen keyboard + trackpad for the lower screen (GPUI layer-shell, virtual-keyboard, fcitx5 + Mozc candidate bar).
- Current `origin/main` at handoff: `e92a7bf` (“Don't warp the pointer when refocusing DSI-1 after a deck touch”).
- Live binary on the Duo (`~/.local/bin/lowerdeck`, 2026-12-07 02:08 JST) sha256 `eee15171c3a28539454b1718ce00a449a0415698f4d18df0e6ea29b9c6e4954a`, built on the Duo from the working tree that adds theme hot reload, SIGUSR hide/show, the restack crash fix and the pad-first UI (previous builds kept as `lowerdeck.bak-pre-theme` / `.bak-pre-restackfix` / `.bak-pre-uilayout` / `.bak-pre-padlabel` / `.bak-pre-glyph` / `.bak-pre-ui2` / `.bak-pre-tilefocus` / `.bak-pre-settings` / `.bak-pre-layouticons`).
- The lowerdeck binary is **not** shipped in omarchy-duolite; build it from omarchy-lowerdeck and install to `~/.local/bin/lowerdeck`.

## Device access

Typical hop (dev host **mbl-zx01**, user `megablacklabel` — do **not** probe other usernames, zx01 has fail2ban):

```
ssh -o ConnectTimeout=60 mbl-zx01 'ssh -o BatchMode=yes alarm@100.73.141.10 bash -s' < script
```

- Duo Lite on Tailscale: `100.73.141.10` (hostname `duo-lite` / `duolite`). User `alarm`. `sudo -n` works on the live install.
- mbl-zx01 on Tailscale: `100.67.19.52`.
- LAN Wi-Fi fallback used in this project: `192.168.1.231`.
- USB gadget fallback: device `10.55.0.1`, PC side `10.55.0.2/24` (the Stage B image overlay’s sshd listens only on `10.55.0.1`; the live install also has Tailscale / Wi-Fi access).

These addresses are private LAN / tailnet only. Never add passwords, SSH private keys, API tokens, or `OPENCODE_GO_API_KEY` to the repo or to chat.

The owner often works from **mbl-k12**. A checkout for other agents was requested at `/home/megablacklabel/develop/omarchy-duolite` on mbl-zx01. Confirm before writing anywhere else on zx01 or on mbl-macbook.

If a box → zx01 SSH hop is wedged, the box uses userspace tailscaled (`/home/box/tailscale/tailscaled --tun=userspace-networking` with state under `/home/box/tailscale-state/`). Restart that daemon only on the box, not on zx01, and only if needed.

## Live config and rollback

User-side files and enable policy: `docs/live-user-config.md`.

Important live behaviour (do not “fix” this by enabling extra units unless asked):

- `duo-pin-dsi1.service` and `duo-alsa-route.service` are **enabled**.
- `lowerdeck.service` and `lowerdeck-watchdog.timer` stay **disabled** as unit files. Hyprland autostart runs `duo-lowerdeck.sh`, which starts `lowerdeck.service` (`Restart=always`) and the watchdog timer.

Rollback copies already on the live device (restore only with owner approval):

- Hypr: `~/.config/hypr/hyprland.lua.bak-menudp1`, `.bak-nowarp`; `duo-dsi1-menus.lua.bak-nowarp`; `autostart.lua.bak-wvkbd` (and `.bak-squeekboard`); `input.lua.bak-hidekey`, `.bak-hideontouch`.
- lowerdeck binaries: `~/.local/bin/lowerdeck.bak-pre-tapdrag`, `.bak-pre-restack`, `.bak-pre-heal`, `.bak-nowarp`, `.bak-restack-crash`, `.bak-before-this-deploy`; `duo-lowerdeck.sh.bak-menudp1`.
- Quiet boot / Plymouth: see `docs/quiet-boot.md` (`.bak-quietboot`, `.bak-boot2` / `boot3` / `boot4`, `/var/backups/omarchy-duolite/`). Quick theme-only revert: set `Theme=omarchy` in `/etc/plymouth/plymouthd.conf`.
- Quiet fan: stock DTB is `…/sm6125-retroid-pocket-duo-lite.dtb.stock` on the FAT boot partition.

Do not delete `~/.local/bin/lowerdeck.gz.part` (~4.8 MB leftover from a transfer) unless the owner asks.

## Quiet boot

See `docs/quiet-boot.md` and `scripts/quiet-boot/`.

- Default BLS + extlinux cmdline includes `quiet splash logo.nologo loglevel=3 rd.udev.log_level=3 systemd.show_status=false vt.global_cursor_default=0`. Keep the verbose boot entry. Keep `rdinit=/duo-init`; do **not** replace the duolinux initrd with a generic mkinitcpio Plymouth image.
- Plymouth theme `omarchy-duo` parks non-primary heads, preferring a portrait head (DSI-1) then largest area, and centres the logo on that head.
- Parking heads was not enough on this device’s DRM (shared sprite origin); the **DP-1 / `serial0-0` (panel-bottom) backlight is blanked** during the splash and restored after `plymouth quit`. Never write the top screen’s PWM backlight (`/sys/class/backlight/backlight`).
- Owner visually confirmed the bottom logo is gone (2026-12-06). Tux “penguins” are gone (`logo.nologo`).
- Optional leftover: the logo can remain ~20 s after Hyprland starts (`duo-plymouth-hold` waits for a Hyprland/Wayland socket or 45 s).

## Safety rules

- **No ABL / OpenABL rewrite, and no eMMC (`mmcblk1`) writes**, without a confirmed backup, a recovery path, and **explicit owner approval**. Moving the install to eMMC would wipe Android. The owner handles OpenABL; agents do not flash it.
- **Ask before changing** Hyprland config, autostart, or boot files on the device, unless the owner already asked for that specific fix.
- Confirm before changing anything on **mbl-zx01** or **mbl-macbook**, except the zx01 path the owner already authorized.
- Do not guess usernames on zx01 (fail2ban).
- Do not touch eMMC even when an SD path looks similar (`mmcblk0` is the SD card: p1 `ROCKNIX` FAT `/boot`, p2 `STORAGE` root). Quiet-fan / quiet-boot writes, when approved, target the SD boot partition only.
- Never commit or print passwords, private keys, or API tokens. Default first-boot credentials are not recorded in this repo; the live `alarm` password was changed on first login.

## Lessons learned (do not regress)

- **Verify input fixes through the real compositor path.** Injecting events only into lowerdeck is not enough. Use a uinput virtual touchscreen mapped live to DP-1.
- **Omarchy Quickshell overlays** (`omarchy-keyboard-panel-dismiss`, `omarchy-menu`) open on the *focused* monitor. A pad tap can move focus to DP-1, so menus appear on the bottom screen and a dismiss layer can sit above lowerdeck (second tap closed the panel). Fixes: lowerdeck recreates its layer-shell role so it restacks above the dismiss layer; `duo-pin-dsi1.service` watches Hyprland `socket2` for `focusedmon>>DP-1` and refocuses DSI-1.
- **`cursor:no_warps = true`** is required. Refocusing DSI-1 otherwise warps the pointer to the monitor centre (`warp_on_monitor_change = 0` was not enough on Hyprland 0.57.2 for this focus path). It also disables warp-on-window-switch.
- **Wayland `Protocol error`:** lowerdeck could stay alive, spin (~60% CPU), and fill a log (~894 MB) with the layer gone. It must **exit on protocol/dispatch error**. `Restart=always` / `RestartSec=1` plus a 5 s watchdog bring it back.
- **Plymouth on this DRM:** parking a second head works under X11 fake multi-head, but not on the Duo panels. Blank the bottom backlight during splash instead. A missing `ScriptFile` (`omarchy.script`) once hid the logo on both screens; the installer must point at `omarchy-duo.script`.

## Open issues

See `docs/implementation-plan.md` and `docs/image-build-todo.md` for the full checkbox list. Highlights:

- Rebuild the SD image so it includes today’s live fixes (lowerdeck, quiet boot, quiet fan, user overlay, packages, sshd/Tailscale).
- Hand-check drag-and-drop in a real app (file manager / browser) from the pad and the keys-view trackpad.
- Voice / voxtype end-to-end is parked (optional; if installed, `voxtype config set osd.enabled false`).
- Power saving is waiting for the owner to pick items: brightness, idle dim, screensaver, blur/animations, CPU cap, Wi-Fi powersave, bar modules, Bluetooth.
- A menu summoned in the same instant as a bottom-screen touch can still land on DP-1.
- Optional: shorten the ~20 s logo hold after Hyprland starts.
- Leftover `~/.local/bin/lowerdeck.gz.part` on the Duo (do not delete without asking).
- lowerdeck: Hide key / SIGUSR show-hide / input-method auto-show, and theme hot-reload, are not implemented (`omarchy-lowerdeck` `docs/STATUS.md`).
- Finger confirmation of the no-warp pad fix is still a review leftover (uinput verification was done).

## Handoff convention

Work in Japanese with the owner unless they ask otherwise. Do not write to the Duo, zx01 (outside an authorized path), or this repo without a clear request. Prefer updating the repo to match the live device rather than overwriting live files with a stale overlay.
