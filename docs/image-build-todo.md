# Image-build TODO

Items already applied on the live Duo Lite SD install that should be folded
into `build-alarm-duolite.sh` / the image overlay the next time the card
image is rebuilt. Do not flash or rewrite a card until that rebuild is
reviewed.

- [ ] Quiet fan DTB (already documented in the README). Keep the stock DTB
  as `.dtb.stock`.
- [ ] omarchy-lowerdeck on the bottom screen, fcitx5 + Mozc, and the
  autostart switch away from wvkbd.
- [ ] Cursor flicker workaround (`cursor:hide_on_touch` vs Omarchy bar
  glassy toggle reload).
- [ ] Pad: two-finger tap = right click; two ways to drag; three-finger
  swipe = scroll. Real drag-and-drop in a file manager / browser still
  needs a visual check.
- [ ] Packages already needed on the live system: `socat`,
  `xdg-terminal-exec`, `upower`. Dictation (voxtype) is optional / AUR.
- [ ] sshd: listen on Wi-Fi, key-only auth; Tailscale.
- [ ] **Quiet boot (see `docs/quiet-boot.md`):**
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
