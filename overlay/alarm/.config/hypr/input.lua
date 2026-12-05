-- Duo Lite personal overrides. Omarchy loads this file via require("hypr.input")
-- after its defaults, so only the lines we need to change belong here.
--
-- hide_on_touch = false: a finger on the pad would otherwise hide the cursor
-- (Hyprland 0.57 marks last-input as touch). Confirmed on the live system.
-- hide_on_key_press = false: typing on the deck would otherwise hide the cursor.
-- Approved for the live install; include it so a new image matches that behaviour.

hl.config({
  cursor = {
    hide_on_touch = false,
    hide_on_key_press = false,
  },
})
