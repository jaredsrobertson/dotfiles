-- =============================================================================
-- Hyprland config — SDDM greeter session (Lua, Hyprland >= 0.55)
-- Install to: /var/lib/sddm/.config/hypr/hyprland.lua
--
-- Replaces greeter-hyprland.conf. The hyprlang file is what triggers the
-- "config format deprecated" notice on the login screen, and hyprlang support
-- is gone entirely in Hyprland 0.57.
-- =============================================================================

-- GPU pick (AQ_DRM_DEVICES), detected per boot from sysfs via hw.lua
-- (bootstrap installs it next to this file; same module as the session):
--   Intel iGPU + NVIDIA  -> "intel:nvidia"   laptop in Hybrid (panel on Intel)
--   NVIDIA (+ AMD iGPU)  -> "nvidia"         laptop in Discrete, desktop
-- The desktop's 9800X3D iGPU (AMD) has no display and is never listed.
-- pcall: a missing hw.lua must not take the rest of the greeter config down.
local ok, hw = pcall(require, "hw")
if ok then
    local card = hw.cards()
    if card.intel and card.nvidia then
        hl.env("AQ_DRM_DEVICES", hw.card(card.intel) .. ":" .. hw.card(card.nvidia))
    elseif card.nvidia or card.intel then
        hl.env("AQ_DRM_DEVICES", hw.card(card.nvidia or card.intel))
    end
end

-- Wayland
hl.env("QT_QPA_PLATFORM", "wayland")
hl.env("QT_WAYLAND_DISABLE_WINDOWDECORATION", "1")
hl.env("XDG_CURRENT_DESKTOP", "Hyprland")
hl.env("XDG_SESSION_TYPE", "wayland")

-- Wildcard: whatever panel the machine has
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })

hl.config({
    general = {
        border_size   = 0,
        gaps_in       = 0,
        gaps_out      = 0,
        allow_tearing = false,
    },
    decoration = {
        rounding = 0,
        shadow   = { enabled = false },
        blur     = { enabled = false },
    },
    animations = { enabled = false },
    input = {
        kb_layout          = "us",
        numlock_by_default = true,
    },
    misc = {
        disable_hyprland_logo    = true,
        disable_splash_rendering = true,
        mouse_move_enables_dpms  = true,
        key_press_enables_dpms   = true,
    },
})

-- No autostart: SDDM manages the greeter process.
