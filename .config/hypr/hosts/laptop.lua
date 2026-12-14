-- =============================================================================
-- Host: laptop  (Intel + Nvidia RTX 4070 Laptop, internal eDP-1/eDP-2)
--
-- Selected at RUNTIME by hyprland.lua via chassis/battery detection.
-- =============================================================================

-- GPU pick. The BIOS/Vantage MUX decides which GPU drives the panel, and
-- Windows can flip it, so the mode is detected every launch from sysfs:
--   Discrete -> NVIDIA only. AQ_DRM_DEVICES = nvidia.
--   Hybrid   -> Intel drives the panel; NVIDIA owns HDMI/DP. Any GPU listed in
--               AQ_DRM_DEVICES is held open by Hyprland and never sleeps, so
--               NVIDIA is added only if an external display is plugged in at
--               login (plugging one in later needs a re-login). Firefox/Zen
--               VA-API is pinned to Intel's render node (MOZ_DRM_DEVICE) so the
--               video decoder doesn't open and wake NVIDIA.
-- Card numbers shuffle between boots (no early KMS), so look them up.
-- /dev/dri/cardN form only: AQ_DRM_DEVICES splits on ':', by-path names break.
-- Same detection as sddm-theme/greeter-hyprland.lua.
do
    local function readLine(path)
        local f = io.open(path, "r")
        if not f then return nil end
        local line = f:read("*l")
        f:close()
        return line
    end

    -- first node of each vendor among /sys/class/drm/<prefix><n>
    local function findNodes(prefix, from)
        local intel, nvidia
        for n = from, from + 15 do
            local vendor = readLine("/sys/class/drm/" .. prefix .. n .. "/device/vendor")
            if vendor == "0x8086" and not intel then
                intel = n
            elseif vendor == "0x10de" and not nvidia then
                nvidia = n
            end
        end
        return intel, nvidia
    end

    local function externalConnected(card)
        for _, conn in ipairs({ "HDMI-A-1", "HDMI-A-2", "DP-1", "DP-2", "DP-3", "DP-4" }) do
            if readLine("/sys/class/drm/card" .. card .. "-" .. conn .. "/status") == "connected" then
                return true
            end
        end
        return false
    end

    local intel, nvidia = findNodes("card", 0)

    if intel and nvidia then
        local devices = "/dev/dri/card" .. intel
        if externalConnected(nvidia) then
            devices = devices .. ":/dev/dri/card" .. nvidia
        end
        hl.env("AQ_DRM_DEVICES", devices)

        local intelRender = findNodes("renderD", 128)
        if intelRender then
            hl.env("MOZ_DRM_DEVICE", "/dev/dri/renderD" .. intelRender, true)
        end
    elseif nvidia or intel then
        hl.env("AQ_DRM_DEVICES", "/dev/dri/card" .. (nvidia or intel))
    end
end

-- Internal panel — `preferred` reads the panel's best advertised mode from
-- EDID. Scale is a user preference, so it stays explicit.
-- The connector name depends on the MUX: eDP-1 on NVIDIA (Discrete), eDP-2 on
-- Intel (Hybrid). Same panel, so the same rule for both.
for _, output in ipairs({ "eDP-1", "eDP-2" }) do
    hl.monitor({
        output   = output,
        -- `highrr` = highest refresh at the best resolution. Plain `preferred`
        -- picks the EDID preferred-mode flag, which on this panel is 60Hz.
        -- Low Power (hypr/power.lua): 60 Hz, named explicitly. "preferred"
        -- is not 60 Hz on this panel once Intel drives it (Hybrid).
        mode     = require("power").lowPower() and "2560x1600@60" or "highrr",
        position = "auto",
        scale    = 1.33,
    })
end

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
