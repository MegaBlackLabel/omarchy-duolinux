-- Duo Lite personal overrides. Omarchy loads this file via require("hypr.input")
-- after its defaults, so only the lines we need to change belong here.
--
-- hide_on_touch = false: a finger on the pad would otherwise hide the cursor
-- (Hyprland 0.57 marks last-input as touch). Confirmed on the live system.
-- hide_on_key_press = false: typing on the deck would otherwise hide the cursor.
-- Approved for the live install; include it so a new image matches that behaviour.

-- Duo Lite: tie each touch panel to its screen
hl.device({ name = "himax-touchscreen", output = "DSI-1", transform = 1 })
hl.device({ name = "generic-ft5x06-(a0)", output = "DP-1" })

hl.config({
  cursor = {
    hide_on_touch = false,
    hide_on_key_press = false,
  },
})

-- Click/tap to focus. With follow_mouse = 1, a pointer event over the window
-- you just left pulls the keyboard focus back to it: after L1 + D-pad moves the
-- focus, the deck cursor sitting in the old window re-focuses it.
hl.config({ input = { follow_mouse = 0 } })
