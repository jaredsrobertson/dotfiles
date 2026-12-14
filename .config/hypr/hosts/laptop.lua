-- =============================================================================
-- Host: laptop  (Intel + Nvidia RTX 4070 Laptop, internal eDP-1)
--
-- Selected at RUNTIME by hyprland.lua via chassis/battery detection.
-- =============================================================================

-- GPU pick (AQ_DRM_DEVICES). The BIOS/Vantage MUX decides which GPU drives
-- the panel, and Windows can flip it, so the mode is detected every launch:
--   Hybrid   -> Intel + NVIDIA visible -> "intel:nvidia" (render on Intel,
--               dGPU sleeps; NVIDIA kept for its external ports)
--   Discrete -> NVIDIA only            -> "nvidia"
-- Card numbers shuffle between boots (no early KMS), so look them up in sysfs.
-- /dev/dri/cardN form only: AQ_DRM_DEVICES splits on ':', by-path names break.
-- Same logic as sddm-theme/greeter-hyprland.lua.
do
    local function readLine(path)
        local f = io.open(path, "r")
        if not f then return nil end
        local line = f:read("*l")
        f:close()
        return line
    end

    local intel, nvidia
    for n = 0, 15 do
        local vendor = readLine("/sys/class/drm/card" .. n .. "/device/vendor")
        if vendor == "0x8086" and not intel then
            intel = "/dev/dri/card" .. n
        elseif vendor == "0x10de" and not nvidia then
            nvidia = "/dev/dri/card" .. n
        end
    end

    if intel and nvidia then
        hl.env("AQ_DRM_DEVICES", intel .. ":" .. nvidia)
    elseif nvidia or intel then
        hl.env("AQ_DRM_DEVICES", nvidia or intel)
    end
end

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
