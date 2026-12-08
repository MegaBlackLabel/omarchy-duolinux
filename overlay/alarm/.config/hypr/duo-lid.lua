-- Blank and wake the Duo's two panels with the lid, even on AC power, and
-- dismiss an open card first so it cannot linger after wake.
hl.unbind("switch:on:Lid Switch")
hl.unbind("switch:off:Lid Switch")
o.bind("switch:on:Lid Switch", nil, "duo-lid-close", { locked = true })
o.bind("switch:off:Lid Switch", nil, "duo-lid-open", { locked = true })
