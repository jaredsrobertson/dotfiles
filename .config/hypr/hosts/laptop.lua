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
    input = {
        touchpad = {
            disable_while_typing = false,
            natural_scroll       = true,   -- content follows fingers
            clickfinger_behavior = true,   -- 2-finger click = right, 3 = middle
            -- scroll_factor     = 0.7,    -- uncomment for slower scrolling
        },
    },

    -- Workspace swipe feel (values carried over from the hyprlang config)
    gestures = {
        workspace_swipe_distance                 = 700,
        workspace_swipe_cancel_ratio             = 0.2,
        workspace_swipe_min_speed_to_force       = 5,
        workspace_swipe_direction_lock           = true,
        workspace_swipe_direction_lock_threshold = 10,
        workspace_swipe_create_new               = true,
    },
})

-- Three-finger horizontal swipe: previous / next workspace
hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })
