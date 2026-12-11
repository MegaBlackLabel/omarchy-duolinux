#!/bin/sh
set -eu
alsactl --file "$HOME/.config/alsa/asound.state" restore
# Wait for the shell: flipping the card profile restarts the audio
# stack (PipeWire/WirePlumber churn) and competed with Hyprland's
# backend init on slow boots (observed 2026-12-12). The route only
# matters once the desktop is usable.
for _ in $(seq 1 240); do
  omarchy-shell shell ping >/dev/null 2>&1 && break
  sleep 0.5
done
pactl set-card-profile alsa_card.platform-sound off
sleep 0.5
pactl set-card-profile alsa_card.platform-sound pro-audio
# Nodes can take a moment to appear after the profile flip.
i=0
while [ "$i" -lt 10 ]; do
  if pactl list short sinks 2>/dev/null | grep -q 'alsa_output.platform-sound.pro-output-0' \
    && pactl list short sources 2>/dev/null | grep -q 'alsa_input.platform-sound.pro-input-2'; then
    break
  fi
  i=$((i + 1))
  sleep 0.3
done
pactl set-default-sink alsa_output.platform-sound.pro-output-0 || true
pactl set-default-source alsa_input.platform-sound.pro-input-2 || true
