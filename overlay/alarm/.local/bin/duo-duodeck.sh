#!/bin/bash
set -euo pipefail

LOG="${HOME}/.duo-duodeck.log"
exec >>"$LOG" 2>&1

ts() { date '+%Y-%m-%dT%H:%M:%S%z'; }
log() { echo "$(ts) $*"; }

log "duo-duodeck start pid=$$"
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ] && [ -d "${XDG_RUNTIME_DIR}/hypr" ]; then
  HYPRLAND_INSTANCE_SIGNATURE=$(ls "${XDG_RUNTIME_DIR}/hypr/" | head -1 || true)
  export HYPRLAND_INSTANCE_SIGNATURE
fi
export WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}"
export DBUS_SESSION_BUS_ADDRESS="${DBUS_SESSION_BUS_ADDRESS:-unix:path=${XDG_RUNTIME_DIR}/bus}"

log "env XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-} HYPRLAND_INSTANCE_SIGNATURE=${HYPRLAND_INSTANCE_SIGNATURE:-} WAYLAND_DISPLAY=${WAYLAND_DISPLAY:-} PATH=${PATH:-}"

wait_for_dp1() {
  local i
  for i in $(seq 1 40); do
    if hyprctl monitors 2>/dev/null | grep -q '^Monitor DP-1'; then
      log "DP-1 is available"
      return 0
    fi
    sleep 0.5
  done
  log "timeout waiting for DP-1"
  hyprctl monitors || true
  return 1
}

wait_for_duodeck_on_dp1() {
  local i line
  for i in $(seq 1 25); do
    line=$(hyprctl layers 2>/dev/null | awk '
      /^Monitor / { mon=$2; sub(/:$/, "", mon) }
      /namespace: duodeck/ && mon == "DP-1" { print; found=1; exit }
      END { exit found ? 0 : 1 }
    ' || true)
    if [ -n "$line" ]; then
      log "duodeck layer on DP-1: $line"
      return 0
    fi
    sleep 0.2
  done
  log "timeout waiting for duodeck on DP-1"
  hyprctl layers || true
  return 1
}

wait_for_dp1

# The deck must not appear before the startup lock engages: on slow
# boots duodeck maps during Hyprland autostart while duo.lock is still
# loading, leaving the unlocked desktop (and keyboard) exposed on DP-1
# for tens of seconds (the duo-plymouth-hold backlight stays off until
# lock-engage, which also hides an early-mapped deck). Detect engage
# via the shell log marker (IPC status replies lagged 10-40 s during
# lock setup); fall back to status polls. The no-lock exit is delayed
# 30 s so a startup-lock request in flight is not raced.
wait_for_lock() {
  local i out logf
  for i in $(seq 1 240); do
    logf=$(ls -t "${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"/quickshell/by-id/*/log.qslog 2>/dev/null | head -n 1)
    if [ -n "$logf" ] && grep -qE "omarchy lock .*session-locked=true" "$logf" 2>/dev/null; then
      log "session locked (shell log); starting duodeck"
      return 0
    fi
    if (( i % 8 == 0 )); then
      out=$(OMARCHY_PATH="${OMARCHY_PATH:-/usr/share/omarchy}" timeout 3 omarchy-shell lock status 2>/dev/null || true)
      case "$out" in
        *'"locked":true'*)
          log "session locked; starting duodeck"
          return 0
          ;;
        *'"requested":false'*)
          if (( i >= 60 )); then
            log "no lock requested; starting duodeck"
            return 0
          fi
          ;;
      esac
    fi
    sleep 0.5
  done
  log "timeout waiting for session lock; starting duodeck anyway"
}

wait_for_lock

# Prefer the persistent user unit (Restart=always). Fall back to systemd-run.
UNIT_SRC="${HOME}/.config/systemd/user/duodeck.service"
if [ -f "$UNIT_SRC" ]; then
  systemctl --user stop duo-wvkbd.service duodeck-test.service 2>/dev/null || true
  # Stop a leftover transient systemd-run unit if it is not our file-backed one.
  if systemctl --user show duodeck.service -p FragmentPath --value 2>/dev/null | grep -q '/run/user/'; then
    systemctl --user stop duodeck.service 2>/dev/null || true
    sleep 0.3
  fi
  systemctl --user daemon-reload || true
  if systemctl --user start duodeck.service; then
    log "started duodeck.service (Restart=always)"
  else
    log "systemctl start duodeck.service failed; falling back to systemd-run"
    systemctl --user stop duodeck.service 2>/dev/null || true
    systemd-run --user --unit=duodeck --collect --property=Restart=always --property=RestartSec=1 \
      -E WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}" \
      -E RUST_LOG=info,zbus=warn,tracing=warn \
      bash -c 'exec "$HOME/.local/bin/duodeck" >> "$HOME/duodeck.log" 2>&1' \
      && log "started duodeck via systemd-run unit=duodeck" \
      || { log "systemd-run failed; falling back to setsid"; setsid --fork bash -c 'exec "$HOME/.local/bin/duodeck" >> "$HOME/duodeck.log" 2>&1'; }
  fi
else
  systemctl --user stop duo-wvkbd.service duodeck-test.service duodeck.service || true
  systemctl --user reset-failed duo-wvkbd.service duodeck-test.service duodeck.service || true
  if systemd-run --user --unit=duodeck --collect --property=Restart=always --property=RestartSec=1 \
    -E WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-1}" \
    -E RUST_LOG=info,zbus=warn,tracing=warn \
    bash -c 'exec "$HOME/.local/bin/duodeck" >> "$HOME/duodeck.log" 2>&1'; then
    log "started duodeck via systemd-run unit=duodeck (no unit file yet)"
  else
    log "systemd-run failed; falling back to setsid"
    setsid --fork bash -c 'exec "$HOME/.local/bin/duodeck" >> "$HOME/duodeck.log" 2>&1'
  fi
fi

if ! wait_for_duodeck_on_dp1; then
  log "continuing after duodeck DP-1 wait failure"
fi

hyprctl dispatch 'hl.dsp.focus({ monitor = "DSI-1" })' || true

# Ensure the watchdog timer is running if installed.
if [ -f "${HOME}/.config/systemd/user/duodeck-watchdog.timer" ]; then
  systemctl --user daemon-reload || true
  systemctl --user start duodeck-watchdog.timer || true
fi
if [ -f "${HOME}/.config/systemd/user/duo-pin-dsi1.service" ]; then
  systemctl --user start duo-pin-dsi1.service || true
fi

log "duo-duodeck done"
