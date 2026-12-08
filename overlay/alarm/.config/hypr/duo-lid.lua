-- Blank and light the Duo's two panels with the lid, on AC too.
-- The Duo reports its lid switch as gpio-keys-lid, not "Lid Switch", so
-- Omarchy's default lid binds never fired on this device.
local lid = "gpio-keys-lid"
for _, k in ipairs({ "switch:on:Lid Switch", "switch:off:Lid Switch", "switch:on:" .. lid, "switch:off:" .. lid }) do
    pcall(hl.unbind, k)
end
o.bind("switch:on:" .. lid, "Duo: blank both panels (lid close)", "/home/alarm/.local/bin/duo-lid-close", { locked = true })
o.bind("switch:off:" .. lid, "Duo: light both panels (lid open)", "/home/alarm/.local/bin/duo-lid-open", { locked = true })
