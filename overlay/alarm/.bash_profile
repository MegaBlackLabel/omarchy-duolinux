#
# ~/.bash_profile
#

[[ -f ~/.bashrc ]] && . ~/.bashrc

# Duo Lite: start the Hyprland session on the autologin tty1. This is the
# autostart Omarchy's shell profile normally provides; omarchy-apply-system
# cannot run on the ext4 rootfs (its snapper step needs btrfs), so ship it
# in the image instead.
if [[ -z $DISPLAY && $XDG_VTNR -eq 1 ]] && command -v uwsm >/dev/null && [[ ! -e /run/duo-autostart-done ]]; then
  touch /run/duo-autostart-done
  # Plymouth (via duo-plymouth-hold) holds tty1 until it quits or times
  # out at 180s; uwsm's env preloader cannot determine the VT session
  # (ENOTTY) while Plymouth owns the VT, so wait for it to go away first.
  for _ in $(seq 1 150); do
    [[ -e /run/plymouth/pid ]] || break
    sleep 2
  done
  exec uwsm start hyprland.desktop
fi
