-- =============================================================================
-- Host: laptop  (Intel + Nvidia RTX 4070 Laptop, internal eDP-1)
--
-- Selected at RUNTIME by hyprland.lua via chassis/battery detection.
-- =============================================================================

-- Internal panel — `preferred` reads the panel's best advertised mode from
-- EDID. Scale is a user preference, so it stays explicit.
hl.monitor({
    output   = "eDP-1",
    -- `highrr` = highest refresh at the best resolution. Plain `preferred`
    -- picks the EDID preferred-mode flag, which on this panel is 60Hz.
    mode     = "highrr",
    position = "auto",
    scale    = 1.33,
})

-- Wildcard fallback for any external display (dock/HDMI/DP)
hl.monitor({
    output   = "",
    mode     = "preferred",
    position = "auto",
    scale    = "auto",
})

hl.config({
    input    = {
        touchpad = {
            disable_while_typing = false,
        },
    },
})	
