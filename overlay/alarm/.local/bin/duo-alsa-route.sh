#!/bin/sh
set -eu
# Best-effort: several mixer controls (HPH Impedance/Type) refuse writes
# as the alarm user (EPERM, seen on kernel 7.3.8), which aborted the whole
# route before the profile flip below. The pro-audio speaker path does not
# depend on this restore (audible verified 2026-12-21), so tolerate failure.
alsactl --file "$HOME/.config/alsa/asound.state" restore || true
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
# Prefer the loudness DSP virtual sink (90-duo-loudness.conf) as default;
# fall back to the raw pro sink if the filter-chain node is absent.
pactl set-default-sink effect_input.speaker_loudness 2>/dev/null \
  || pactl set-default-sink alsa_output.platform-sound.pro-output-0 || true
pactl set-default-source alsa_input.platform-sound.pro-input-2 || true
