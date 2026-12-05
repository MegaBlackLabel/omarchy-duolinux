# Live user-side config (alarm)

Files under `overlay/alarm/` reproduce today's Duo Lite user configuration
on a new image. They are the copies shipped in
[omarchy-lowerdeck](https://github.com/MegaBlackLabel/omarchy-lowerdeck)
(`e92a7bf` and later) plus the Hypr input / autostart / voxtype notes from
the live install. No secrets or models are included.

Install as user `alarm` (paths in the units are hardcoded to `/home/alarm`).

## Copy

```
install -m 0755 overlay/alarm/.local/bin/* ~/.local/bin/
install -m 0644 overlay/alarm/.config/hypr/duo-dsi1-menus.lua ~/.config/hypr/
install -m 0644 overlay/alarm/.config/systemd/user/* ~/.config/systemd/user/
```

Do **not** replace the whole Omarchy `hyprland.lua` or `autostart.lua`. Append:

- `require("hypr.duo-dsi1-menus")` at the end of `~/.config/hypr/hyprland.lua`
  (see `overlay/alarm/.config/hypr/hyprland.lua.snippet`).
- `o.launch_on_start("/home/alarm/.local/bin/duo-lowerdeck.sh")` in
  `~/.config/hypr/autostart.lua` (see the matching snippet). The previous
  wvkbd autostart is saved on the live system as `autostart.lua.bak-wvkbd`.

`overlay/alarm/.config/hypr/input.lua` is the Duo personal override file
loaded by `require("hypr.input")`. If the image already has an `input.lua`
with other overrides, merge the `cursor` block instead of overwriting.

```
hl.config({
  cursor = {
    hide_on_touch = false,
    hide_on_key_press = false,
  },
})
```

Enable the user units (linger is not required if autologin starts a graphical
session):

```
systemctl --user daemon-reload
systemctl --user enable --now lowerdeck.service duo-pin-dsi1.service lowerdeck-watchdog.timer
```

The lowerdeck binary itself comes from the omarchy-lowerdeck build, not this
repo. Install it to `~/.local/bin/lowerdeck`.

## Voxtype (OSD off)

Dictation is optional (AUR / CPU build + a model). After it is installed, turn
the on-screen OSD off so it does not cover a panel:

```
voxtype config set osd.enabled false
```

Do not copy a live voxtype config into the image (it may contain machine-local
paths). The model file is not shipped here.

## Rollback (live)

- Menus / pin: restore `~/.config/hypr/hyprland.lua.bak-menudp1` (or
  `.bak-nowarp`) and remove `duo-dsi1-menus.lua`.
  `systemctl --user disable --now duo-pin-dsi1.service lowerdeck-watchdog.timer`
- Autostart: `cp ~/.config/hypr/autostart.lua.bak-wvkbd ~/.config/hypr/autostart.lua`
  then `systemctl --user stop lowerdeck.service` and `~/.local/bin/duo-osk.sh`
